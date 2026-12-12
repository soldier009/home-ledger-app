import 'dart:convert';
import 'dart:async';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'database.dart';

/// 同步过程中的可展示错误。
class SyncException implements Exception {
  SyncException(this.message);

  final String message;

  @override
  String toString() => message;
}

// ------------------------------------------------------------ 配置

class SyncConfig {
  const SyncConfig({
    required this.server,
    required this.username,
    required this.password,
    required this.folder,
    required this.secret,
    this.proxyUrl = '',
    this.proxyToken = '',
  });

  const SyncConfig.empty()
      : server = '',
        username = '',
        password = '',
        folder = '家账',
        secret = '',
        proxyUrl = '',
        proxyToken = '';

  final String server;
  final String username;
  final String password;
  final String folder;

  /// 备份口令；留空则明文上传（界面会提示不安全）。
  final String secret;

  /// App 与网页版统一经 Cloudflare Worker 中转。
  final String proxyUrl;
  final String proxyToken;

  bool get isConfigured =>
      proxyUrl.trim().isNotEmpty && proxyToken.isNotEmpty;

  String get host {
    final raw = proxyUrl.trim();
    final uri = Uri.tryParse(raw);
    return uri?.host.isNotEmpty == true ? uri!.host : raw;
  }
}

class SyncConfigStore {
  static const _serverKey = 'sync.server';
  static const _usernameKey = 'sync.username';
  static const _passwordKey = 'sync.password';
  static const _folderKey = 'sync.folder';
  static const _secretKey = 'sync.secret';
  static const _proxyUrlKey = 'sync.proxy_url';
  static const _proxyTokenKey = 'sync.proxy_token';
  static const _lastAtKey = 'sync.last_at';

  Future<SyncConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    return SyncConfig(
      server: prefs.getString(_serverKey) ?? '',
      username: prefs.getString(_usernameKey) ?? '',
      password: prefs.getString(_passwordKey) ?? '',
      folder: prefs.getString(_folderKey) ?? '家账',
      secret: prefs.getString(_secretKey) ?? '',
      proxyUrl: prefs.getString(_proxyUrlKey) ?? '',
      proxyToken: prefs.getString(_proxyTokenKey) ?? '',
    );
  }

  Future<void> save(SyncConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_serverKey, config.server.trim());
    await prefs.setString(_usernameKey, config.username.trim());
    await prefs.setString(_passwordKey, config.password);
    await prefs.setString(
      _folderKey,
      config.folder.trim().isEmpty ? '家账' : config.folder.trim(),
    );
    await prefs.setString(_secretKey, config.secret);
    await prefs.setString(_proxyUrlKey, config.proxyUrl.trim());
    await prefs.setString(_proxyTokenKey, config.proxyToken);
  }

  Future<DateTime?> lastSyncAt() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getInt(_lastAtKey);
    if (value == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(value);
  }

  Future<void> markSynced() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_lastAtKey, DateTime.now().millisecondsSinceEpoch);
  }
}

// ------------------------------------------------------------ 加密

class BackupCrypto {
  static const _iterations = 120000;
  static const _prefix = 'home-ledger-aes-gcm';

  /// 口令为空时直接返回明文。
  static Future<String> encrypt(String plainText, String password) async {
    if (password.isEmpty) return plainText;
    final salt = _randomBytes(16);
    final key = await _deriveKey(password, salt, _iterations);
    final box = await Cryptography.instance.aesGcm().encrypt(
      utf8.encode(plainText),
      secretKey: key,
    );
    return jsonEncode({
      'format': _prefix,
      'version': 1,
      'iterations': _iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(box.nonce),
      'data': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    });
  }

  static bool isEncrypted(String payload) {
    try {
      final decoded = jsonDecode(payload);
      return decoded is Map &&
          decoded['format'] == _prefix &&
          decoded['salt'] is String &&
          decoded['data'] is String;
    } on FormatException {
      return false;
    }
  }

  static Future<String> decrypt(String payload, String password) async {
    if (password.isEmpty) {
      throw SyncException('云端备份已加密，请先在配置里填写备份口令');
    }
    final decoded = jsonDecode(payload);
    if (decoded is! Map || decoded['format'] != _prefix) {
      throw SyncException('云端文件不是家账备份');
    }
    final salt = base64Decode(decoded['salt'] as String);
    final iterations = (decoded['iterations'] as num?)?.toInt() ?? _iterations;
    final key = await _deriveKey(password, salt, iterations);
    final box = SecretBox(
      base64Decode(decoded['data'] as String),
      nonce: base64Decode(decoded['nonce'] as String),
      mac: Mac(base64Decode(decoded['mac'] as String)),
    );
    try {
      final clear = await Cryptography.instance
          .aesGcm()
          .decrypt(box, secretKey: key);
      return utf8.decode(clear);
    } catch (_) {
      throw SyncException('备份口令不对，无法解密');
    }
  }

  static Future<SecretKey> _deriveKey(
    String password,
    List<int> salt,
    int iterations,
  ) {
    final algorithm = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    return algorithm.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );
  }

  static List<int> _randomBytes(int length) {
    final random = Random.secure();
    return List<int>.generate(length, (_) => random.nextInt(256));
  }
}

// ------------------------------------------------------------ WebDAV

class WebDavClient {
  WebDavClient(this.config, {http.Client? client})
      : _client = client ?? http.Client();

  static const fileName = 'home-ledger.json.enc';

  final SyncConfig config;
  final http.Client _client;

  bool get _useProxy => config.proxyUrl.trim().isNotEmpty;

  Map<String, String> get _auth => _useProxy
      ? {'authorization': 'Bearer ${config.proxyToken}'}
      : {
          'authorization':
              'Basic ${base64Encode(utf8.encode('${config.username}:${config.password}'))}',
        };

  Uri get _proxyUri {
    final uri = Uri.tryParse(config.proxyUrl.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw SyncException('Worker 地址不正确，请填写完整的 https:// 地址');
    }
    final query = Map<String, String>.from(uri.queryParameters)
      ..['folder'] = config.folder.trim().isEmpty ? '家账' : config.folder.trim();
    return uri.replace(queryParameters: query);
  }

  Uri get _folderUri {
    if (_useProxy) return _proxyUri;
    final buffer = StringBuffer(config.server.trim());
    if (!buffer.toString().endsWith('/')) buffer.write('/');
    for (final part in config.folder.trim().split('/')) {
      final segment = part.trim();
      if (segment.isEmpty) continue;
      buffer.write(Uri.encodeComponent(segment));
      buffer.write('/');
    }
    return Uri.parse(buffer.toString());
  }

  Uri get _fileUri {
    if (_useProxy) return _proxyUri;
    final folder = _folderUri.toString();
    return Uri.parse(
      '${folder.endsWith('/') ? folder : '$folder/'}'
      '${Uri.encodeComponent(fileName)}',
    );
  }

  /// 云端没有文件时返回 null。
  Future<String?> download() async {
    try {
      final response = await _client
          .get(_fileUri, headers: _auth)
          .timeout(const Duration(seconds: 45));
      if (response.statusCode == 404) return null;
      _check(response, '下载');
      return utf8.decode(response.bodyBytes);
    } on TimeoutException {
      throw SyncException('读取云端超时，请检查网络后重试');
    } on http.ClientException {
      throw SyncException(_connectionMessage);
    }
  }

  Future<void> upload(String content) async {
    try {
      var response = await _client
          .put(
            _fileUri,
            headers: {..._auth, 'content-type': 'application/octet-stream'},
            body: utf8.encode(content),
          )
          .timeout(const Duration(seconds: 60));
      if (response.statusCode == 409 && !_useProxy) {
        // 目录不存在：建一层目录后重试一次；Worker 会自行处理目录。
        await _createFolder();
        response = await _client
            .put(
              _fileUri,
              headers: {..._auth, 'content-type': 'application/octet-stream'},
              body: utf8.encode(content),
            )
            .timeout(const Duration(seconds: 60));
      }
      _check(response, '上传');
    } on TimeoutException {
      throw SyncException('上传超时，请检查网络后重试');
    } on http.ClientException {
      throw SyncException(_connectionMessage);
    }
  }

  String get _connectionMessage => _useProxy
      ? '无法连接 Cloudflare Worker，请检查地址和网络'
      : '无法连接网盘，请检查服务器地址和网络';

  Future<void> _createFolder() async {
    final request = http.Request('MKCOL', _folderUri)
      ..headers.addAll(_auth);
    final response = await _client.send(request);
    await response.stream.drain<void>();
  }

  void _check(http.Response response, String action) {
    if (response.statusCode >= 300) {
      final detail = _responseMessage(response);
      if (detail != null) throw SyncException('$action失败：$detail');
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw SyncException(
        _useProxy ? '$action失败：同步访问令牌不正确' : '$action失败：账号或应用密码不正确',
      );
    }
    if (response.statusCode >= 300) {
      throw SyncException('$action失败：HTTP ${response.statusCode}');
    }
  }

  String? _responseMessage(http.Response response) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map && decoded['error'] is String) {
        return decoded['error'] as String;
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

// ------------------------------------------------------------ 同步数据

class SyncResult {
  const SyncResult({required this.applied, required this.conflicts});

  final int applied;
  final int conflicts;
}

class RestoreReport {
  const RestoreReport({
    required this.properties,
    required this.accounts,
    required this.snapshots,
    required this.payments,
    required this.bills,
  });

  final int properties;
  final int accounts;
  final int snapshots;
  final int payments;
  final int bills;

  int get total => properties + accounts + snapshots + payments + bills;
}

class MergeReport {
  MergeReport({this.applied = 0, this.conflicts = 0});

  int applied;
  int conflicts;
}

class SyncService {
  SyncService({required this.db, SyncConfigStore? store, this.httpClient})
      : _store = store ?? SyncConfigStore();

  final AppDatabase db;
  final SyncConfigStore _store;
  final http.Client? httpClient;

  Future<DateTime?> lastSyncAt() => _store.lastSyncAt();

  /// 拉取云端 → 按 uuid/时间戳合并 → 回传合并结果。
  Future<SyncResult> sync({void Function(String step)? onStep}) async {
    final config = await _store.load();
    _ensureConfigured(config);
    final client = WebDavClient(config, client: httpClient);

    var applied = 0;
    var conflicts = 0;
    onStep?.call('正在读取云端…');
    final remote = await client.download();
    if (remote != null && remote.trim().isNotEmpty) {
      onStep?.call('正在解密并合并…');
      final payload = await _decode(remote, config);
      _ensureFormat(payload);
      final report = await mergeSyncPayload(db, payload);
      applied = report.applied;
      conflicts = report.conflicts;
    }

    onStep?.call('正在加密本机数据…');
    final payload = buildSyncPayload(await db.loadSyncData());
    final content = await BackupCrypto.encrypt(jsonEncode(payload), config.secret);
    onStep?.call('正在上传…');
    await client.upload(content);
    await _store.markSynced();

    return SyncResult(applied: applied, conflicts: conflicts);
  }

  /// 用云端数据整体覆盖本机（换机或本机数据损坏时使用）。
  Future<RestoreReport> restore() async {
    final config = await _store.load();
    _ensureConfigured(config);
    final client = WebDavClient(config, client: httpClient);
    final remote = await client.download();
    if (remote == null || remote.trim().isEmpty) {
      throw SyncException('云端还没有备份，请先执行一次同步');
    }
    final payload = await _decode(remote, config);
    _ensureFormat(payload);
    return restoreFromPayload(db, payload);
  }

  void _ensureConfigured(SyncConfig config) {
    if (!config.isConfigured) {
      throw SyncException('请先填写 Cloudflare Worker 地址和同步访问令牌');
    }
  }

  void _ensureFormat(Map<String, dynamic> payload) {
    if (payload['format'] != 'home-ledger-sync') {
      throw SyncException('云端文件不是家账同步数据');
    }
  }

  Future<Map<String, dynamic>> _decode(String raw, SyncConfig config) async {
    final text = BackupCrypto.isEncrypted(raw)
        ? await BackupCrypto.decrypt(raw, config.secret)
        : raw;
    final decoded = jsonDecode(text);
    if (decoded is! Map) throw SyncException('云端文件格式无法识别');
    return decoded.cast<String, dynamic>();
  }
}

String _keyOf(String? uuid, String prefix, int id) =>
    uuid ?? 'legacy-$prefix-$id';

Map<String, dynamic> buildSyncPayload(SyncData data) {
  final paymentKeys = {
    for (final row in data.payments) row.id: _keyOf(row.uuid, 'pay', row.id),
  };
  final billKeys = {
    for (final row in data.bills) row.id: _keyOf(row.uuid, 'bill', row.id),
  };

  return {
    'format': 'home-ledger-sync',
    'version': 2,
    'exported_at': DateTime.now().toIso8601String(),
    'properties': [
      for (final row in data.properties)
        {
          'id': row.id,
          'name': row.name,
          'address': row.address,
          'role_label': row.roleLabel,
          'archived': row.archived,
          'updated_at': row.updatedAt ?? 0,
          'deleted_at': row.deletedAt,
        },
    ],
    'accounts': [
      for (final row in data.accounts)
        {
          'id': row.id,
          'property_id': row.propertyId,
          'kind': row.kind,
          'name': row.name,
          'settlement_mode': row.settlementMode,
          'low_balance_threshold': row.lowBalanceThreshold,
          'account_no': row.accountNo,
          'meter_no': row.meterNo,
          'parent_account_id': row.parentAccountId,
          'sort_order': row.sortOrder,
          'updated_at': row.updatedAt ?? 0,
          'deleted_at': row.deletedAt,
        },
    ],
    'snapshots': [
      for (final row in data.snapshots)
        {
          'uuid': _keyOf(row.uuid, 'snap', row.id),
          'account_id': row.accountId,
          'date': row.date.toIso8601String(),
          'balance': row.balance,
          'note': row.note,
          'updated_at': row.updatedAt ?? 0,
          'deleted_at': row.deletedAt,
        },
    ],
    'payments': [
      for (final row in data.payments)
        {
          'uuid': _keyOf(row.uuid, 'pay', row.id),
          'account_id': row.accountId,
          'type': row.type,
          'date': row.date.toIso8601String(),
          'amount': row.amount,
          'note': row.note,
          'updated_at': row.updatedAt ?? 0,
          'deleted_at': row.deletedAt,
        },
    ],
    'bills': [
      for (final row in data.bills)
        {
          'uuid': _keyOf(row.uuid, 'bill', row.id),
          'account_id': row.accountId,
          'title': row.title,
          'period_start': row.periodStart.toIso8601String(),
          'period_end': row.periodEnd.toIso8601String(),
          'amount_due': row.amountDue,
          'due_date': row.dueDate.toIso8601String(),
          'updated_at': row.updatedAt ?? 0,
          'deleted_at': row.deletedAt,
        },
    ],
    'readings': [
      for (final row in data.readings)
        {
          'uuid': _keyOf(row.uuid, 'read', row.id),
          'account_id': row.accountId,
          'property_id': row.propertyId,
          'date': row.date.toIso8601String(),
          'cumulative': row.cumulative,
          'note': row.note,
          'updated_at': row.updatedAt ?? 0,
          'deleted_at': row.deletedAt,
        },
    ],
    'allocations': [
      for (final row in data.allocations)
        {
          'uuid': _keyOf(row.uuid, 'alloc', row.id),
          'payment_uuid': paymentKeys[row.paymentId] ?? '',
          'bill_uuid': billKeys[row.billId] ?? '',
          'amount': row.amount,
          'updated_at': row.updatedAt ?? 0,
          'deleted_at': row.deletedAt,
        },
    ],
  };
}

// ------------------------------------------------------------ 合并

Future<MergeReport> mergeSyncPayload(
  AppDatabase db,
  Map<String, dynamic> payload,
) async {
  final report = MergeReport();
  await db.transaction(() async {
    await _mergeProperties(db, payload, report);
    await _mergeAccounts(db, payload, report);
    await _mergeSnapshots(db, payload, report);
    await _mergePayments(db, payload, report);
    await _mergeBills(db, payload, report);
    await _mergeReadings(db, payload, report);
    await _mergeAllocations(db, payload, report);
  });
  return report;
}

Future<void> _mergeProperties(
  AppDatabase db,
  Map<String, dynamic> payload,
  MergeReport report,
) async {
  final local = {
    for (final row in await db.select(db.properties).get()) row.id: row,
  };
  for (final item in _rows(payload['properties'])) {
    final id = _text(item['id']);
    if (id == null || id.isEmpty) continue;
    final remoteUpdated = _int(item['updated_at']);
    final existing = local[id];
    if (existing == null) {
      await db.into(db.properties).insert(
            PropertiesCompanion.insert(
              id: id,
              name: _text(item['name']) ?? '未命名房产',
              address: Value(_text(item['address'])),
              roleLabel: Value(_text(item['role_label']) ?? '自住'),
              archived: Value(item['archived'] == true),
              updatedAt: Value(remoteUpdated),
              deletedAt: Value(_intOrNull(item['deleted_at'])),
            ),
          );
      report.applied++;
      continue;
    }
    final localUpdated = existing.updatedAt ?? 0;
    if (remoteUpdated > localUpdated) {
      await (db.update(db.properties)..where((t) => t.id.equals(id))).write(
        PropertiesCompanion(
          name: Value(_text(item['name']) ?? existing.name),
          address: Value(_text(item['address'])),
          roleLabel: Value(_text(item['role_label']) ?? existing.roleLabel),
          archived: Value(item['archived'] == true),
          updatedAt: Value(remoteUpdated),
          deletedAt: Value(_intOrNull(item['deleted_at'])),
        ),
      );
      report.applied++;
    } else if (remoteUpdated == localUpdated && _propertyDiffers(existing, item)) {
      await db.into(db.properties).insert(
            PropertiesCompanion.insert(
              id: newSyncId('p-conflict-'),
              name: '${_text(item['name']) ?? existing.name}（冲突副本）',
              address: Value(_text(item['address'])),
              roleLabel: Value(_text(item['role_label']) ?? existing.roleLabel),
              archived: Value(item['archived'] == true),
              updatedAt: Value(nowMillis()),
            ),
          );
      report.conflicts++;
    }
  }
}

Future<void> _mergeAccounts(
  AppDatabase db,
  Map<String, dynamic> payload,
  MergeReport report,
) async {
  final local = {
    for (final row in await db.select(db.accounts).get()) row.id: row,
  };
  for (final item in _rows(payload['accounts'])) {
    final id = _text(item['id']);
    final propertyId = _text(item['property_id']);
    if (id == null || id.isEmpty || propertyId == null || propertyId.isEmpty) {
      continue;
    }
    final remoteUpdated = _int(item['updated_at']);
    final existing = local[id];
    if (existing == null) {
      await db.into(db.accounts).insert(
            AccountsCompanion.insert(
              id: id,
              propertyId: propertyId,
              kind: _text(item['kind']) ?? 'other',
              name: _text(item['name']) ?? '未命名账户',
              settlementMode: _text(item['settlement_mode']) ?? 'billed',
              lowBalanceThreshold: Value(_doubleOrNull(item['low_balance_threshold'])),
              accountNo: Value(_text(item['account_no'])),
              meterNo: Value(_text(item['meter_no'])),
              parentAccountId: Value(_text(item['parent_account_id'])),
              sortOrder: Value(_int(item['sort_order'])),
              updatedAt: Value(remoteUpdated),
              deletedAt: Value(_intOrNull(item['deleted_at'])),
            ),
          );
      report.applied++;
      continue;
    }
    final localUpdated = existing.updatedAt ?? 0;
    if (remoteUpdated > localUpdated) {
      await (db.update(db.accounts)..where((t) => t.id.equals(id))).write(
        AccountsCompanion(
          propertyId: Value(propertyId),
          kind: Value(_text(item['kind']) ?? existing.kind),
          name: Value(_text(item['name']) ?? existing.name),
          settlementMode:
              Value(_text(item['settlement_mode']) ?? existing.settlementMode),
          lowBalanceThreshold:
              Value(_doubleOrNull(item['low_balance_threshold'])),
          accountNo: Value(_text(item['account_no'])),
          meterNo: Value(_text(item['meter_no'])),
          parentAccountId: Value(_text(item['parent_account_id'])),
          sortOrder: Value(_int(item['sort_order'])),
          updatedAt: Value(remoteUpdated),
          deletedAt: Value(_intOrNull(item['deleted_at'])),
        ),
      );
      report.applied++;
    } else if (remoteUpdated == localUpdated && _accountDiffers(existing, item)) {
      await db.into(db.accounts).insert(
            AccountsCompanion.insert(
              id: newSyncId('a-conflict-'),
              propertyId: propertyId,
              kind: _text(item['kind']) ?? existing.kind,
              name: '${_text(item['name']) ?? existing.name}（冲突副本）',
              settlementMode:
                  _text(item['settlement_mode']) ?? existing.settlementMode,
              lowBalanceThreshold:
                  Value(_doubleOrNull(item['low_balance_threshold'])),
              accountNo: Value(_text(item['account_no'])),
              meterNo: Value(_text(item['meter_no'])),
              sortOrder: Value(_int(item['sort_order'])),
              updatedAt: Value(nowMillis()),
            ),
          );
      report.conflicts++;
    }
  }
}

Future<void> _mergeSnapshots(
  AppDatabase db,
  Map<String, dynamic> payload,
  MergeReport report,
) async {
  final local = {
    for (final row in await db.select(db.balanceSnapshots).get())
      _keyOf(row.uuid, 'snap', row.id): row,
  };
  for (final item in _rows(payload['snapshots'])) {
    final uuid = _text(item['uuid']);
    final accountId = _text(item['account_id']);
    if (uuid == null || uuid.isEmpty || accountId == null || accountId.isEmpty) {
      continue;
    }
    final remoteUpdated = _int(item['updated_at']);
    final deletedAt = _intOrNull(item['deleted_at']);
    final existing = local[uuid];
    if (existing == null) {
      await db.into(db.balanceSnapshots).insert(
            BalanceSnapshotsCompanion(
              uuid: Value(uuid),
              accountId: Value(accountId),
              date: Value(_date(item['date'])),
              balance: Value(_double(item['balance'])),
              note: Value(_text(item['note'])),
              updatedAt: Value(remoteUpdated),
              deletedAt: Value(deletedAt),
            ),
          );
      report.applied++;
      continue;
    }
    final localUpdated = existing.updatedAt ?? 0;
    if (remoteUpdated > localUpdated) {
      await (db.update(db.balanceSnapshots)
            ..where((t) => t.id.equals(existing.id)))
          .write(
        BalanceSnapshotsCompanion(
          accountId: Value(accountId),
          date: Value(_date(item['date'])),
          balance: Value(_double(item['balance'])),
          note: Value(_text(item['note'])),
          updatedAt: Value(remoteUpdated),
          deletedAt: Value(deletedAt),
        ),
      );
      report.applied++;
    } else if (remoteUpdated == localUpdated && _snapshotDiffers(existing, item)) {
      await db.into(db.balanceSnapshots).insert(
            BalanceSnapshotsCompanion(
              uuid: Value(newSyncId('snap-conflict-')),
              accountId: Value(accountId),
              date: Value(_date(item['date'])),
              balance: Value(_double(item['balance'])),
              note: Value(_copyNote(_text(item['note']))),
              updatedAt: Value(nowMillis()),
            ),
          );
      report.conflicts++;
    }
  }
}

Future<void> _mergePayments(
  AppDatabase db,
  Map<String, dynamic> payload,
  MergeReport report,
) async {
  final local = {
    for (final row in await db.select(db.payments).get())
      _keyOf(row.uuid, 'pay', row.id): row,
  };
  for (final item in _rows(payload['payments'])) {
    final uuid = _text(item['uuid']);
    final accountId = _text(item['account_id']);
    if (uuid == null || uuid.isEmpty || accountId == null || accountId.isEmpty) {
      continue;
    }
    final remoteUpdated = _int(item['updated_at']);
    final deletedAt = _intOrNull(item['deleted_at']);
    final existing = local[uuid];
    if (existing == null) {
      await db.into(db.payments).insert(
            PaymentsCompanion(
              uuid: Value(uuid),
              accountId: Value(accountId),
              type: Value(_text(item['type']) ?? 'topup'),
              date: Value(_date(item['date'])),
              amount: Value(_double(item['amount'])),
              note: Value(_text(item['note'])),
              updatedAt: Value(remoteUpdated),
              deletedAt: Value(deletedAt),
            ),
          );
      report.applied++;
      continue;
    }
    final localUpdated = existing.updatedAt ?? 0;
    if (remoteUpdated > localUpdated) {
      await (db.update(db.payments)
            ..where((t) => t.id.equals(existing.id)))
          .write(
        PaymentsCompanion(
          accountId: Value(accountId),
          type: Value(_text(item['type']) ?? existing.type),
          date: Value(_date(item['date'])),
          amount: Value(_double(item['amount'])),
          note: Value(_text(item['note'])),
          updatedAt: Value(remoteUpdated),
          deletedAt: Value(deletedAt),
        ),
      );
      report.applied++;
    } else if (remoteUpdated == localUpdated && _paymentDiffers(existing, item)) {
      await db.into(db.payments).insert(
            PaymentsCompanion(
              uuid: Value(newSyncId('pay-conflict-')),
              accountId: Value(accountId),
              type: Value(_text(item['type']) ?? existing.type),
              date: Value(_date(item['date'])),
              amount: Value(_double(item['amount'])),
              note: Value(_copyNote(_text(item['note']))),
              updatedAt: Value(nowMillis()),
            ),
          );
      report.conflicts++;
    }
  }
}

Future<void> _mergeBills(
  AppDatabase db,
  Map<String, dynamic> payload,
  MergeReport report,
) async {
  final local = {
    for (final row in await db.select(db.bills).get())
      _keyOf(row.uuid, 'bill', row.id): row,
  };
  for (final item in _rows(payload['bills'])) {
    final uuid = _text(item['uuid']);
    final accountId = _text(item['account_id']);
    if (uuid == null || uuid.isEmpty || accountId == null || accountId.isEmpty) {
      continue;
    }
    final remoteUpdated = _int(item['updated_at']);
    final deletedAt = _intOrNull(item['deleted_at']);
    final existing = local[uuid];
    if (existing == null) {
      await db.into(db.bills).insert(
            BillsCompanion(
              uuid: Value(uuid),
              accountId: Value(accountId),
              title: Value(_text(item['title']) ?? '账单'),
              periodStart: Value(_date(item['period_start'])),
              periodEnd: Value(_date(item['period_end'])),
              amountDue: Value(_double(item['amount_due'])),
              dueDate: Value(_date(item['due_date'])),
              updatedAt: Value(remoteUpdated),
              deletedAt: Value(deletedAt),
            ),
          );
      report.applied++;
      continue;
    }
    final localUpdated = existing.updatedAt ?? 0;
    if (remoteUpdated > localUpdated) {
      await (db.update(db.bills)..where((t) => t.id.equals(existing.id))).write(
        BillsCompanion(
          accountId: Value(accountId),
          title: Value(_text(item['title']) ?? existing.title),
          periodStart: Value(_date(item['period_start'])),
          periodEnd: Value(_date(item['period_end'])),
          amountDue: Value(_double(item['amount_due'])),
          dueDate: Value(_date(item['due_date'])),
          updatedAt: Value(remoteUpdated),
          deletedAt: Value(deletedAt),
        ),
      );
      report.applied++;
    } else if (remoteUpdated == localUpdated && _billDiffers(existing, item)) {
      await db.into(db.bills).insert(
            BillsCompanion(
              uuid: Value(newSyncId('bill-conflict-')),
              accountId: Value(accountId),
              title: Value('${_text(item['title']) ?? existing.title}（冲突副本）'),
              periodStart: Value(_date(item['period_start'])),
              periodEnd: Value(_date(item['period_end'])),
              amountDue: Value(_double(item['amount_due'])),
              dueDate: Value(_date(item['due_date'])),
              updatedAt: Value(nowMillis()),
            ),
          );
      report.conflicts++;
    }
  }
}

Future<void> _mergeReadings(
  AppDatabase db,
  Map<String, dynamic> payload,
  MergeReport report,
) async {
  final local = {
    for (final row in await db.select(db.readings).get())
      _keyOf(row.uuid, 'read', row.id): row,
  };
  for (final item in _rows(payload['readings'])) {
    final uuid = _text(item['uuid']);
    final accountId = _text(item['account_id']);
    final propertyId = _text(item['property_id']);
    if (uuid == null ||
        uuid.isEmpty ||
        accountId == null ||
        accountId.isEmpty ||
        propertyId == null ||
        propertyId.isEmpty) {
      continue;
    }
    final remoteUpdated = _int(item['updated_at']);
    final deletedAt = _intOrNull(item['deleted_at']);
    final existing = local[uuid];
    if (existing == null) {
      await db.into(db.readings).insert(
            ReadingsCompanion(
              uuid: Value(uuid),
              accountId: Value(accountId),
              propertyId: Value(propertyId),
              date: Value(_date(item['date'])),
              cumulative: Value(_double(item['cumulative'])),
              note: Value(_text(item['note'])),
              updatedAt: Value(remoteUpdated),
              deletedAt: Value(deletedAt),
            ),
          );
      report.applied++;
      continue;
    }
    final localUpdated = existing.updatedAt ?? 0;
    if (remoteUpdated > localUpdated) {
      await (db.update(db.readings)
            ..where((t) => t.id.equals(existing.id)))
          .write(
        ReadingsCompanion(
          accountId: Value(accountId),
          propertyId: Value(propertyId),
          date: Value(_date(item['date'])),
          cumulative: Value(_double(item['cumulative'])),
          note: Value(_text(item['note'])),
          updatedAt: Value(remoteUpdated),
          deletedAt: Value(deletedAt),
        ),
      );
      report.applied++;
    } else if (remoteUpdated == localUpdated && _readingDiffers(existing, item)) {
      await db.into(db.readings).insert(
            ReadingsCompanion(
              uuid: Value(newSyncId('read-conflict-')),
              accountId: Value(accountId),
              propertyId: Value(propertyId),
              date: Value(_date(item['date'])),
              cumulative: Value(_double(item['cumulative'])),
              note: Value(_copyNote(_text(item['note']))),
              updatedAt: Value(nowMillis()),
            ),
          );
      report.conflicts++;
    }
  }
}

Future<void> _mergeAllocations(
  AppDatabase db,
  Map<String, dynamic> payload,
  MergeReport report,
) async {
  final paymentIds = {
    for (final row in await db.select(db.payments).get())
      _keyOf(row.uuid, 'pay', row.id): row.id,
  };
  final billIds = {
    for (final row in await db.select(db.bills).get())
      _keyOf(row.uuid, 'bill', row.id): row.id,
  };
  final local = {
    for (final row in await db.select(db.paymentAllocations).get())
      _keyOf(row.uuid, 'alloc', row.id): row,
  };
  for (final item in _rows(payload['allocations'])) {
    final uuid = _text(item['uuid']);
    final paymentId = paymentIds[_text(item['payment_uuid'])];
    final billId = billIds[_text(item['bill_uuid'])];
    if (uuid == null || uuid.isEmpty || paymentId == null || billId == null) {
      continue;
    }
    final remoteUpdated = _int(item['updated_at']);
    final deletedAt = _intOrNull(item['deleted_at']);
    final existing = local[uuid];
    if (existing == null) {
      await db.into(db.paymentAllocations).insert(
            PaymentAllocationsCompanion(
              uuid: Value(uuid),
              paymentId: Value(paymentId),
              billId: Value(billId),
              amount: Value(_double(item['amount'])),
              updatedAt: Value(remoteUpdated),
              deletedAt: Value(deletedAt),
            ),
          );
      report.applied++;
      continue;
    }
    final localUpdated = existing.updatedAt ?? 0;
    if (remoteUpdated > localUpdated) {
      await (db.update(db.paymentAllocations)
            ..where((t) => t.id.equals(existing.id)))
          .write(
        PaymentAllocationsCompanion(
          paymentId: Value(paymentId),
          billId: Value(billId),
          amount: Value(_double(item['amount'])),
          updatedAt: Value(remoteUpdated),
          deletedAt: Value(deletedAt),
        ),
      );
      report.applied++;
    }
  }
}

// ------------------------------------------------------------ 覆盖恢复

Future<RestoreReport> restoreFromPayload(
  AppDatabase db,
  Map<String, dynamic> payload,
) async {
  await db.transaction(() async {
    await db.delete(db.paymentAllocations).go();
    await db.delete(db.balanceSnapshots).go();
    await db.delete(db.readings).go();
    await db.delete(db.payments).go();
    await db.delete(db.bills).go();
    await db.delete(db.accounts).go();
    await db.delete(db.properties).go();

    for (final item in _rows(payload['properties'])) {
      final id = _text(item['id']);
      if (id == null || id.isEmpty) continue;
      await db.into(db.properties).insert(
            PropertiesCompanion.insert(
              id: id,
              name: _text(item['name']) ?? '未命名房产',
              address: Value(_text(item['address'])),
              roleLabel: Value(_text(item['role_label']) ?? '自住'),
              archived: Value(item['archived'] == true),
              updatedAt: Value(_int(item['updated_at'])),
              deletedAt: Value(_intOrNull(item['deleted_at'])),
            ),
          );
    }

    for (final item in _rows(payload['accounts'])) {
      final id = _text(item['id']);
      final propertyId = _text(item['property_id']);
      if (id == null || id.isEmpty || propertyId == null || propertyId.isEmpty) {
        continue;
      }
      await db.into(db.accounts).insert(
            AccountsCompanion.insert(
              id: id,
              propertyId: propertyId,
              kind: _text(item['kind']) ?? 'other',
              name: _text(item['name']) ?? '未命名账户',
              settlementMode: _text(item['settlement_mode']) ?? 'billed',
              lowBalanceThreshold: Value(_doubleOrNull(item['low_balance_threshold'])),
              accountNo: Value(_text(item['account_no'])),
              meterNo: Value(_text(item['meter_no'])),
              parentAccountId: Value(_text(item['parent_account_id'])),
              sortOrder: Value(_int(item['sort_order'])),
              updatedAt: Value(_int(item['updated_at'])),
              deletedAt: Value(_intOrNull(item['deleted_at'])),
            ),
          );
    }

    final paymentIds = <String, int>{};
    for (final item in _rows(payload['payments'])) {
      final uuid = _text(item['uuid']);
      final accountId = _text(item['account_id']);
      if (uuid == null || uuid.isEmpty || accountId == null || accountId.isEmpty) {
        continue;
      }
      final id = await db.into(db.payments).insert(
            PaymentsCompanion(
              uuid: Value(uuid),
              accountId: Value(accountId),
              type: Value(_text(item['type']) ?? 'topup'),
              date: Value(_date(item['date'])),
              amount: Value(_double(item['amount'])),
              note: Value(_text(item['note'])),
              updatedAt: Value(_int(item['updated_at'])),
              deletedAt: Value(_intOrNull(item['deleted_at'])),
            ),
          );
      paymentIds[uuid] = id;
    }

    final billIds = <String, int>{};
    for (final item in _rows(payload['bills'])) {
      final uuid = _text(item['uuid']);
      final accountId = _text(item['account_id']);
      if (uuid == null || uuid.isEmpty || accountId == null || accountId.isEmpty) {
        continue;
      }
      final id = await db.into(db.bills).insert(
            BillsCompanion(
              uuid: Value(uuid),
              accountId: Value(accountId),
              title: Value(_text(item['title']) ?? '账单'),
              periodStart: Value(_date(item['period_start'])),
              periodEnd: Value(_date(item['period_end'])),
              amountDue: Value(_double(item['amount_due'])),
              dueDate: Value(_date(item['due_date'])),
              updatedAt: Value(_int(item['updated_at'])),
              deletedAt: Value(_intOrNull(item['deleted_at'])),
            ),
          );
      billIds[uuid] = id;
    }

    for (final item in _rows(payload['snapshots'])) {
      final uuid = _text(item['uuid']);
      final accountId = _text(item['account_id']);
      if (uuid == null || uuid.isEmpty || accountId == null || accountId.isEmpty) {
        continue;
      }
      await db.into(db.balanceSnapshots).insert(
            BalanceSnapshotsCompanion(
              uuid: Value(uuid),
              accountId: Value(accountId),
              date: Value(_date(item['date'])),
              balance: Value(_double(item['balance'])),
              note: Value(_text(item['note'])),
              updatedAt: Value(_int(item['updated_at'])),
              deletedAt: Value(_intOrNull(item['deleted_at'])),
            ),
          );
    }

    for (final item in _rows(payload['readings'])) {
      final uuid = _text(item['uuid']);
      final accountId = _text(item['account_id']);
      final propertyId = _text(item['property_id']);
      if (uuid == null ||
          uuid.isEmpty ||
          accountId == null ||
          accountId.isEmpty ||
          propertyId == null ||
          propertyId.isEmpty) {
        continue;
      }
      await db.into(db.readings).insert(
            ReadingsCompanion(
              uuid: Value(uuid),
              accountId: Value(accountId),
              propertyId: Value(propertyId),
              date: Value(_date(item['date'])),
              cumulative: Value(_double(item['cumulative'])),
              note: Value(_text(item['note'])),
              updatedAt: Value(_int(item['updated_at'])),
              deletedAt: Value(_intOrNull(item['deleted_at'])),
            ),
          );
    }

    for (final item in _rows(payload['allocations'])) {
      final uuid = _text(item['uuid']);
      final paymentId = paymentIds[_text(item['payment_uuid'])];
      final billId = billIds[_text(item['bill_uuid'])];
      if (uuid == null || uuid.isEmpty || paymentId == null || billId == null) {
        continue;
      }
      await db.into(db.paymentAllocations).insert(
            PaymentAllocationsCompanion(
              uuid: Value(uuid),
              paymentId: Value(paymentId),
              billId: Value(billId),
              amount: Value(_double(item['amount'])),
              updatedAt: Value(_int(item['updated_at'])),
              deletedAt: Value(_intOrNull(item['deleted_at'])),
            ),
          );
    }
  });

  final data = await db.loadAll();
  return RestoreReport(
    properties: data.properties.length,
    accounts: data.accounts.length,
    snapshots: data.snapshots.length,
    payments: data.payments.length,
    bills: data.bills.length,
  );
}

// ------------------------------------------------------------ 小工具

List<Map<String, dynamic>> _rows(dynamic value) {
  if (value is! List) return const [];
  return [
    for (final item in value)
      if (item is Map) item.cast<String, dynamic>(),
  ];
}

String? _text(dynamic value) => value is String ? value : null;

int _int(dynamic value) => value is num ? value.toInt() : 0;

int? _intOrNull(dynamic value) => value is num ? value.toInt() : null;

double _double(dynamic value) => value is num ? value.toDouble() : 0;

double? _doubleOrNull(dynamic value) =>
    value is num ? value.toDouble() : null;

DateTime _date(dynamic value) {
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed;
  }
  return DateTime.fromMillisecondsSinceEpoch(0);
}

String? _copyNote(String? note) {
  final base = (note == null || note.trim().isEmpty) ? '另一台设备的修改' : note;
  return '$base（冲突副本）';
}

bool _propertyDiffers(PropertyRow row, Map<String, dynamic> item) =>
    row.name != (_text(item['name']) ?? row.name) ||
    row.address != _text(item['address']) ||
    row.roleLabel != (_text(item['role_label']) ?? row.roleLabel) ||
    row.archived != (item['archived'] == true) ||
    row.deletedAt != _intOrNull(item['deleted_at']);

bool _accountDiffers(AccountRow row, Map<String, dynamic> item) =>
    row.name != (_text(item['name']) ?? row.name) ||
    row.kind != (_text(item['kind']) ?? row.kind) ||
    row.lowBalanceThreshold != _doubleOrNull(item['low_balance_threshold']) ||
    row.accountNo != _text(item['account_no']) ||
    row.meterNo != _text(item['meter_no']) ||
    row.deletedAt != _intOrNull(item['deleted_at']);

bool _snapshotDiffers(SnapshotRow row, Map<String, dynamic> item) =>
    row.accountId != _text(item['account_id']) ||
    row.date.millisecondsSinceEpoch !=
        _date(item['date']).millisecondsSinceEpoch ||
    row.balance != _double(item['balance']) ||
    row.note != _text(item['note']) ||
    row.deletedAt != _intOrNull(item['deleted_at']);

bool _paymentDiffers(PaymentRow row, Map<String, dynamic> item) =>
    row.accountId != _text(item['account_id']) ||
    row.type != (_text(item['type']) ?? row.type) ||
    row.date.millisecondsSinceEpoch !=
        _date(item['date']).millisecondsSinceEpoch ||
    row.amount != _double(item['amount']) ||
    row.note != _text(item['note']) ||
    row.deletedAt != _intOrNull(item['deleted_at']);

bool _billDiffers(BillRow row, Map<String, dynamic> item) =>
    row.accountId != _text(item['account_id']) ||
    row.title != (_text(item['title']) ?? row.title) ||
    row.amountDue != _double(item['amount_due']) ||
    row.dueDate.millisecondsSinceEpoch !=
        _date(item['due_date']).millisecondsSinceEpoch ||
    row.deletedAt != _intOrNull(item['deleted_at']);

bool _readingDiffers(ReadingRow row, Map<String, dynamic> item) =>
    row.accountId != _text(item['account_id']) ||
    row.propertyId != _text(item['property_id']) ||
    row.cumulative != _double(item['cumulative']) ||
    row.note != _text(item['note']) ||
    row.deletedAt != _intOrNull(item['deleted_at']);
