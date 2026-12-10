import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_ledger_app/data/database.dart';
import 'package:home_ledger_app/data/seed.dart';
import 'package:home_ledger_app/domain/calc.dart';
import 'package:home_ledger_app/domain/models.dart';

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
}
