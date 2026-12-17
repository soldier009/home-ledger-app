import 'dart:convert';

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_ledger_app/data/database.dart';
import 'package:home_ledger_app/data/seed.dart';
import 'package:home_ledger_app/data/sync.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _wire(Map<String, dynamic> payload) =>
    jsonDecode(jsonEncode(payload)) as Map<String, dynamic>;

void main() {
  test('网页中转配置可保存并重新读取', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SyncConfigStore();
    await store.save(
      const SyncConfig(
        server: '',
        username: '',
        password: '',
        folder: '家账',
        secret: 'secret',
        proxyUrl: 'https://home-ledger.example.workers.dev',
        proxyToken: 'access-token',
      ),
    );

    final restored = await store.load();
    expect(restored.proxyUrl, 'https://home-ledger.example.workers.dev');
    expect(restored.proxyToken, 'access-token');
    expect(restored.secret, 'secret');
  });

  test('App 与网页版都通过 Worker 上传', () async {
    const config = SyncConfig(
      server: 'https://dav.jianguoyun.com/dav/',
      username: 'legacy@example.com',
      password: 'legacy-password',
      folder: '家账',
      secret: 'secret',
      proxyUrl: 'https://home-ledger.example.workers.dev',
      proxyToken: 'access-token',
    );
    late http.BaseRequest captured;
    final client = WebDavClient(
      config,
      client: MockClient((request) async {
        captured = request;
        return http.Response('', 200);
      }),
    );

    await client.upload('payload');

    expect(config.isConfigured, isTrue);
    expect(captured.method, 'PUT');
    expect(captured.url.origin, 'https://home-ledger.example.workers.dev');
    expect(captured.url.queryParameters['folder'], '家账');
    expect(captured.headers['authorization'], 'Bearer access-token');
  });

  test('只有旧 WebDAV 配置时不视为已完成 Worker 配置', () {
    const config = SyncConfig(
      server: 'https://dav.jianguoyun.com/dav/',
      username: 'legacy@example.com',
      password: 'legacy-password',
      folder: '家账',
      secret: 'secret',
    );
    expect(config.isConfigured, isFalse);
  });

  test('release APK 的清单声明了网络权限', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml');
    expect(manifest.existsSync(), isTrue);
    expect(
      manifest.readAsStringSync(),
      contains('android.permission.INTERNET'),
    );
  });

  test('清空全部数据后同步，另一端旧房产不会复活', () async {
    final source = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(source);
    final target = AppDatabase.forTesting(NativeDatabase.memory());
    await mergeSyncPayload(
      target,
      _wire(buildSyncPayload(await source.loadSyncData())),
    );
    expect((await target.loadAll()).properties, isNotEmpty);

    await source.clearLedgerRecords();
    await mergeSyncPayload(
      target,
      _wire(buildSyncPayload(await source.loadSyncData())),
    );

    final remote = await target.loadAll();
    expect(remote.properties, isEmpty);
    expect(remote.accounts, isEmpty);
    expect(remote.snapshots, isEmpty);

    await source.close();
    await target.close();
  });

  test('删除房产会连带删除账户与记录，并同步到另一端', () async {
    final source = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(source);
    final target = AppDatabase.forTesting(NativeDatabase.memory());
    await mergeSyncPayload(
      target,
      _wire(buildSyncPayload(await source.loadSyncData())),
    );

    expect((await source.loadAll()).properties.length, 3);

    await source.deleteProperty('p2');

    final after = await source.loadAll();
    expect(after.properties.any((p) => p.id == 'p2'), isFalse);
    expect(after.accounts.any((a) => a.propertyId == 'p2'), isFalse);
    expect(after.snapshots.any((s) => s.accountId == 'a6'), isFalse);

    await mergeSyncPayload(
      target,
      _wire(buildSyncPayload(await source.loadSyncData())),
    );
    final remote = await target.loadAll();
    expect(remote.properties.any((p) => p.id == 'p2'), isFalse);
    expect(remote.accounts.any((a) => a.propertyId == 'p2'), isFalse);
    expect(remote.snapshots.any((s) => s.accountId == 'a6'), isFalse);

    await source.close();
    await target.close();
  });

  test('删除账户只影响该账户', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    await db.deleteAccount('a6');

    final data = await db.loadAll();
    expect(data.accounts.any((a) => a.id == 'a6'), isFalse);
    expect(data.accounts.any((a) => a.id == 'a7'), isTrue);
    expect(data.snapshots.any((s) => s.accountId == 'a6'), isFalse);
    expect(data.snapshots.any((s) => s.accountId == 'a7'), isTrue);

    await db.close();
  });

  test('加密往返：同一口令可解密，错误口令失败', () async {
    const plain = '{"format":"home-ledger-sync"}';
    final encrypted = await BackupCrypto.encrypt(plain, 'pass-123');

    expect(encrypted, isNot(plain));
    expect(BackupCrypto.isEncrypted(encrypted), isTrue);
    expect(await BackupCrypto.decrypt(encrypted, 'pass-123'), plain);
    await expectLater(
      BackupCrypto.decrypt(encrypted, 'wrong-pass'),
      throwsA(isA<SyncException>()),
    );
  });

  test('口令为空时保持明文', () async {
    const plain = '{"a":1}';
    expect(await BackupCrypto.encrypt(plain, ''), plain);
    expect(BackupCrypto.isEncrypted(plain), isFalse);
  });

  test('新设备合并后条数一致，重复合并不翻倍', () async {
    final source = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(source);
    final payload = buildSyncPayload(await source.loadSyncData());

    final target = AppDatabase.forTesting(NativeDatabase.memory());
    await mergeSyncPayload(target, _wire(payload));
    await mergeSyncPayload(target, _wire(payload));

    final expected = await source.loadAll();
    final actual = await target.loadAll();
    expect(actual.properties.length, expected.properties.length);
    expect(actual.accounts.length, expected.accounts.length);
    expect(actual.snapshots.length, expected.snapshots.length);
    expect(actual.payments.length, expected.payments.length);
    expect(actual.bills.length, expected.bills.length);
    expect(actual.allocations.length, expected.allocations.length);
    expect(actual.readings.length, expected.readings.length);

    await source.close();
    await target.close();
  });

  test('一端的删除会同步到另一端', () async {
    final source = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(source);
    final target = AppDatabase.forTesting(NativeDatabase.memory());
    await mergeSyncPayload(target, _wire(buildSyncPayload(await source.loadSyncData())));

    final before = (await source.loadAll()).snapshots;
    expect(before, isNotEmpty);
    await source.deleteSnapshot(before.first.id);
    expect((await source.loadAll()).snapshots.length, before.length - 1);

    await mergeSyncPayload(
      target,
      _wire(buildSyncPayload(await source.loadSyncData())),
    );
    expect((await target.loadAll()).snapshots.length, before.length - 1);

    await source.close();
    await target.close();
  });

  test('覆盖恢复得到与云端一致的数据', () async {
    final source = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(source);
    final payload = buildSyncPayload(await source.loadSyncData());

    final target = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(target);
    final report = await restoreFromPayload(target, _wire(payload));

    final expected = await source.loadAll();
    expect(report.snapshots, expected.snapshots.length);
    expect((await target.loadAll()).snapshots.length, expected.snapshots.length);
    expect((await target.loadAll()).payments.length, expected.payments.length);
    expect((await target.loadAll()).allocations.length, expected.allocations.length);

    await source.close();
    await target.close();
  });
}
