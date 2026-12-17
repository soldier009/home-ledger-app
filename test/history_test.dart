import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_ledger_app/data/database.dart';
import 'package:home_ledger_app/data/providers.dart';
import 'package:home_ledger_app/data/seed.dart';
import 'package:home_ledger_app/domain/calc.dart';
import 'package:home_ledger_app/ui/screens/history_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('最后一次快照之后的充值会加进余额', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    final now = DateTime.now();
    final data0 = await db.loadAll();
    final account = data0.accounts.firstWhere((a) => a.id == 'a1');

    await db.addSnapshot(accountId: account.id, date: now, balance: 100);
    await db.addPayment(
      accountId: account.id,
      type: 'recharge',
      date: now.add(const Duration(hours: 1)),
      amount: 4,
    );

    final data = await db.loadAll();
    final info = LedgerCalc.balanceInfo(data, account, now);
    expect(info.balance, closeTo(104, 0.001));

    await db.close();
  });

  test('修改付款金额会反映到报表实付', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    var data = await db.loadAll();
    final now = DateTime.now();
    final payment = data.payments.first;
    final month = DateTime(payment.date.year, payment.date.month, 1);
    final before = LedgerCalc.monthReport(data, 'p1', month, now).paid;

    await db.updatePayment(
      id: payment.id,
      date: payment.date,
      amount: payment.amount + 100,
    );

    data = await db.loadAll();
    final after = LedgerCalc.monthReport(data, 'p1', month, now).paid;
    expect(after, closeTo(before + 100, 0.01));

    await db.close();
  });

  test('把付款改到别的账户后，旧账单分摊会被清掉', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    final data = await db.loadAll();
    final payment = data.payments.first;
    final target =
        data.accounts.firstWhere((item) => item.id != payment.accountId);

    await db.updatePayment(
      id: payment.id,
      date: payment.date,
      amount: payment.amount,
      accountId: target.id,
    );

    final after = await db.loadAll();
    final moved =
        after.payments.firstWhere((item) => item.id == payment.id);
    expect(moved.accountId, target.id);
    expect(
      after.allocations.any((item) => item.paymentId == payment.id),
      isFalse,
    );

    await db.close();
  });

  test('余额记录可以改到别的账户', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    final data = await db.loadAll();
    final snapshot = data.snapshots.first;
    final target = data.accounts.firstWhere(
      (item) => item.id != snapshot.accountId,
    );

    await db.updateSnapshot(
      id: snapshot.id,
      date: snapshot.date,
      balance: snapshot.balance,
      accountId: target.id,
    );

    final after = await db.loadAll();
    expect(
      after.snapshots.firstWhere((item) => item.id == snapshot.id).accountId,
      target.id,
    );

    await db.close();
  });

  test('删除付款会同时清掉账单分摊', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    final data = await db.loadAll();
    final payment = data.payments.first;
    expect(
      data.allocations.where((item) => item.paymentId == payment.id),
      isNotEmpty,
    );

    await db.deletePayment(payment.id);

    final after = await db.loadAll();
    expect(after.payments.any((item) => item.id == payment.id), isFalse);
    expect(
      after.allocations.any((item) => item.paymentId == payment.id),
      isFalse,
    );

    await db.close();
  });

  test('删除账单保留下已缴的付款记录', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    var data = await db.loadAll();
    final bill = data.bills.firstWhere(
      (item) => data.allocations.any((a) => a.billId == item.id),
    );
    final paymentsBefore = data.payments.length;

    await db.deleteBill(bill.id);

    data = await db.loadAll();
    expect(data.bills.any((item) => item.id == bill.id), isFalse);
    expect(data.allocations.any((item) => item.billId == bill.id), isFalse);
    expect(data.payments.length, paymentsBefore);

    await db.close();
  });

  test('修改抄表读数生效，删除后不再出现在历史里', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    var data = await db.loadAll();
    final reading = data.readings.first;

    await db.updateReading(
      id: reading.id,
      date: reading.date,
      cumulative: reading.cumulative + 12.5,
      note: '修正读数',
    );

    data = await db.loadAll();
    final updated = data.readings.firstWhere((item) => item.id == reading.id);
    expect(updated.cumulative, closeTo(reading.cumulative + 12.5, 0.001));
    expect(updated.note, '修正读数');

    await db.deleteReading(reading.id);

    data = await db.loadAll();
    expect(data.readings.any((item) => item.id == reading.id), isFalse);

    await db.close();
  });

  test('清空记账数据会删掉全部记录但保留房产与账户', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    final before = await db.loadAll();
    expect(before.snapshots, isNotEmpty);

    final removed = await db.clearLedgerRecords();
    expect(removed, greaterThan(0));

    final after = await db.loadAll();
    expect(after.snapshots, isEmpty);
    expect(after.payments, isEmpty);
    expect(after.bills, isEmpty);
    expect(after.allocations, isEmpty);
    expect(after.readings, isEmpty);
    expect(after.properties.length, before.properties.length);
    expect(after.accounts.length, before.accounts.length);

    await db.close();
  });

  testWidgets('记录历史页在常见尺寸下不溢出', (tester) async {
    for (final width in [360.0, 390.0]) {
      tester.view.physicalSize = Size(width * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await seedIfEmpty(db);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          // 每轮换 key，避免复用上一轮的筛选状态。
          child: MaterialApp(home: HistoryScreen(key: ValueKey(width))),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('记录历史'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('history-filter-3')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('history-filter-5')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('记录历史'), findsOneWidget);
      expect(find.text('全部时间'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('history-range')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('时间范围'), findsOneWidget);

      await tester.tap(find.text('本月').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('本月'), findsOneWidget);

      final firstName = (await db.loadAll()).properties.first.name;
      await tester.tap(find.byKey(const ValueKey('history-property')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('选择房产'), findsOneWidget);

      await tester.tap(find.text(firstName).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(firstName), findsOneWidget);

      await db.close();
    }
    tester.view.reset();
  });
}
