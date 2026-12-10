import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_ledger_app/data/database.dart';
import 'package:home_ledger_app/data/providers.dart';
import 'package:home_ledger_app/data/seed.dart';
import 'package:home_ledger_app/domain/calc.dart';
import 'package:home_ledger_app/domain/models.dart';
import 'package:home_ledger_app/ui/screens/bill_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('billsFor 汇总账单状态并按待缴优先排序', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    final data = await db.loadAll();
    final bills = LedgerCalc.billsFor(data, 'p1', DateTime.now());

    expect(bills.length, 4);
    expect(bills.any((info) => info.status == BillStatus.partial), isTrue);
    expect(bills.any((info) => info.canPay), isTrue);
    // 已缴清的账单排在最后
    expect(bills.last.status, BillStatus.paid);

    await db.close();
  });

  test('记账单 + 缴账单 会更新待缴金额', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    final billId = await db.addBill(
      accountId: 'a4',
      title: '测试账单',
      periodStart: DateTime(2026, 1, 1),
      periodEnd: DateTime(2026, 1, 31),
      amountDue: 500,
      dueDate: DateTime(2026, 1, 25),
    );

    var data = await db.loadAll();
    var bill = data.bills.firstWhere((item) => item.id == billId);
    expect(LedgerCalc.billRemaining(data, bill), 500);

    await db.addBillPayment(
      billId: billId,
      accountId: 'a4',
      date: DateTime(2026, 1, 5),
      amount: 200,
    );

    data = await db.loadAll();
    bill = data.bills.firstWhere((item) => item.id == billId);
    expect(LedgerCalc.billRemaining(data, bill), 300);
    expect(data.allocations.where((item) => item.billId == billId).length, 1);

    await db.close();
  });

  testWidgets('账单页在常见手机尺寸下不溢出', (tester) async {
    for (final width in [360.0, 390.0, 430.0]) {
      tester.view.physicalSize = Size(width * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await seedIfEmpty(db);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const MaterialApp(home: BillScreen(initialPropertyId: 'p1')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('记账单'), findsOneWidget);
      expect(find.text('缴账单'), findsOneWidget);
      // RenderFlex 溢出会以异常形式抛给 tester
      final firstError = tester.takeException();
      if (firstError is FlutterError) {
        // ignore: avoid_print
        print('WIDTH=$width ERROR=\n${firstError.toStringDeep()}');
      }
      expect(firstError, isNull);

      await tester.tap(find.text('缴账单'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await db.close();
    }
    tester.view.reset();
  });
}
