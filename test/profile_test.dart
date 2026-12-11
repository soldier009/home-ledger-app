import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_ledger_app/data/database.dart';
import 'package:home_ledger_app/data/providers.dart';
import 'package:home_ledger_app/data/seed.dart';
import 'package:home_ledger_app/domain/export.dart';
import 'package:home_ledger_app/ui/screens/profile_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('导出 JSON 包含各表数据且可解析', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);
    final data = await db.loadAll();

    final raw = LedgerExport.toJson(data);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;

    expect(decoded['format'], 'home-ledger-export');
    expect((decoded['properties'] as List).length, data.properties.length);
    expect((decoded['accounts'] as List).length, data.accounts.length);
    expect((decoded['snapshots'] as List).length, data.snapshots.length);
    expect((decoded['payments'] as List).length, data.payments.length);
    expect((decoded['bills'] as List).length, data.bills.length);
    expect(
      (decoded['allocations'] as List).length,
      data.allocations.length,
    );

    final firstSnapshot = (decoded['snapshots'] as List).first
        as Map<String, dynamic>;
    expect(firstSnapshot['account_id'], isA<String>());
    expect(firstSnapshot['balance'], isA<num>());
    expect(DateTime.parse(firstSnapshot['date'] as String), isA<DateTime>());

    await db.close();
  });

  testWidgets('我的页在常见尺寸下不溢出', (tester) async {
    for (final width in [360.0, 390.0]) {
      tester.view.physicalSize = Size(width * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await seedIfEmpty(db);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const MaterialApp(home: ProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('我的'), findsOneWidget);
      expect(find.text('预警阈值'), findsOneWidget);
      expect(find.text('导出全部数据'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await db.close();
    }
    tester.view.reset();
  });

  testWidgets('App 的同步配置与网页版一致', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('配置云端同步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('配置云端同步'));
    await tester.pumpAndSettle();

    expect(find.text('云端同步配置'), findsOneWidget);
    expect(find.text('Worker 地址'), findsOneWidget);
    expect(find.text('同步访问令牌'), findsOneWidget);
    expect(find.text('服务器地址'), findsNothing);
    expect(find.text('应用密码'), findsNothing);
    expect(tester.takeException(), isNull);

    await db.close();
    tester.view.reset();
  });
}
