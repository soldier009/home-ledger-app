import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_ledger_app/data/database.dart';
import 'package:home_ledger_app/data/providers.dart';
import 'package:home_ledger_app/data/seed.dart';
import 'package:home_ledger_app/ui/screens/property_detail_screen.dart';
import 'package:home_ledger_app/ui/screens/property_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('新建房产与账户、修改账户名称', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    final propertyId = await db.addProperty(
      name: '办公室',
      address: '朝阳 · 望京 SOHO',
      roleLabel: '办公',
    );
    var data = await db.loadAll();
    final property = data.properties.firstWhere((item) => item.id == propertyId);
    expect(property.name, '办公室');
    expect(property.roleLabel, '办公');

    final accountId = await db.addAccount(
      propertyId: propertyId,
      kind: 'electric',
      name: '北区电表',
      settlementMode: 'prepaid',
      lowBalanceThreshold: 80,
    );
    data = await db.loadAll();
    final account = data.accounts.firstWhere((item) => item.id == accountId);
    expect(account.propertyId, propertyId);
    expect(account.settlementMode, 'prepaid');
    expect(account.lowBalanceThreshold, 80);

    await db.updateAccount(id: accountId, name: '南区电表', lowBalanceThreshold: 60);
    data = await db.loadAll();
    final updated = data.accounts.firstWhere((item) => item.id == accountId);
    expect(updated.name, '南区电表');
    expect(updated.lowBalanceThreshold, 60);

    await db.updateProperty(
      id: propertyId,
      name: '办公室（新）',
      address: null,
      roleLabel: '出租',
    );
    data = await db.loadAll();
    final renamed =
        data.properties.firstWhere((item) => item.id == propertyId);
    expect(renamed.name, '办公室（新）');
    expect(renamed.address, isNull);
    expect(renamed.roleLabel, '出租');

    await db.close();
  });

  testWidgets('房产页与详情页在常见尺寸下不溢出', (tester) async {
    for (final width in [360.0, 390.0]) {
      tester.view.physicalSize = Size(width * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await seedIfEmpty(db);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const MaterialApp(home: PropertyScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('房产'), findsOneWidget);
      expect(find.text('自住房'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const MaterialApp(
            home: PropertyDetailScreen(propertyId: 'p1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('账户'), findsOneWidget);
      expect(find.text('账单'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await db.close();
    }
    tester.view.reset();
  });
}
