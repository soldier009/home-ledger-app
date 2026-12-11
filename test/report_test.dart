import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_ledger_app/data/database.dart';
import 'package:home_ledger_app/data/providers.dart';
import 'package:home_ledger_app/data/seed.dart';
import 'package:home_ledger_app/domain/calc.dart';
import 'package:home_ledger_app/domain/models.dart';
import 'package:home_ledger_app/ui/screens/report_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('monthReport 区分消耗费用与实付', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    final data = await db.loadAll();
    final now = DateTime.now();
    final thisMonth = DateTime(now.year, now.month, 1);
    final lastMonth = DateTime(now.year, now.month - 1, 1);

    final current = LedgerCalc.monthReport(data, 'p1', thisMonth, now);
    expect(current.expense, greaterThan(0));
    // 样例数据本月只有快照，没有付款
    expect(current.paid, 0);
    expect(current.paymentCount, 0);

    final previous = LedgerCalc.monthReport(data, 'p1', lastMonth, now);
    // 上月缴过物业费，实付应按付款日期落在上月
    expect(previous.billPayment, greaterThanOrEqualTo(1380));
    expect(previous.paid, previous.recharge + previous.billPayment);
    // 物业费按账期摊到上月，消耗里有物业费
    expect(previous.expenseByKind[UtilityKind.property], greaterThan(0));

    await db.close();
  });

  test('expenseSeries 返回连续 6 个月且末点为指定月', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    final data = await db.loadAll();
    final now = DateTime.now();
    final month = DateTime(now.year, now.month, 1);
    final series = LedgerCalc.expenseSeries(data, null, month, today: now);

    expect(series.length, 6);
    expect(series.last.month, month);
    expect(series.first.month, DateTime(now.year, now.month - 5, 1));

    await db.close();
  });

  test('当月报表的消耗与总览本月居住支出一致', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    final data = await db.loadAll();
    final now = DateTime.now();
    final thisMonth = DateTime(now.year, now.month, 1);

    for (final property in data.properties) {
      final report = LedgerCalc.monthReport(data, property.id, thisMonth, now);
      final summary = LedgerCalc.monthlySummary(data, property.id, now);
      expect(
        report.expense,
        closeTo(summary.total, 0.01),
        reason: '${property.name} 的当月消耗应与总览一致',
      );
    }

    await db.close();
  });

  test('同一账户账期重叠的账单会被拒绝，不重叠可创建', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    final data = await db.loadAll();
    final account = data.accounts.firstWhere((a) => a.kind == 'property');
    final existing =
        data.bills.firstWhere((bill) => bill.accountId == account.id);

    await expectLater(
      db.addBill(
        accountId: account.id,
        title: '重复物业费',
        periodStart: existing.periodStart,
        periodEnd: existing.periodEnd,
        amountDue: 100,
        dueDate: existing.dueDate,
      ),
      throwsA(isA<DuplicateBillException>()),
    );

    final nextStart = DateTime(existing.periodEnd.year + 1, 1, 1);
    final id = await db.addBill(
      accountId: account.id,
      title: '次年物业费',
      periodStart: nextStart,
      periodEnd: DateTime(nextStart.year, 12, 31),
      amountDue: 100,
      dueDate: nextStart,
    );
    expect(id, greaterThan(0));

    await db.close();
  });

  testWidgets('报表页在常见手机尺寸下不溢出', (tester) async {
    for (final width in [360.0, 390.0, 430.0]) {
      tester.view.physicalSize = Size(width * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await seedIfEmpty(db);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(home: ReportScreen(key: ValueKey(width))),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('消耗费用'), findsWidgets);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('实付统计').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 回到消耗费用页签
      await tester.tap(find.text('消耗费用').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 点期间可直接选月份
      await tester.tap(find.byKey(const ValueKey('report-period')));
      await tester.pumpAndSettle();
      expect(find.text('选择月份'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pick-month-1')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 月度视图的近 6 个月柱状图也能点开明细
      final monthlyBar = find.byKey(
        ValueKey('trend-bar-${DateTime.now().year}-1'),
      );
      expect(monthlyBar, findsOneWidget);
      await tester.tap(monthlyBar);
      await tester.pumpAndSettle();
      expect(find.text('1 月明细'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tapAt(const Offset(180, 40));
      await tester.pumpAndSettle();

      // 切到年度视图，12 个月柱状与按月明细也不能溢出
      await tester.tap(find.text('年'));
      await tester.pumpAndSettle();
      expect(find.text('按月明细'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 点柱子弹当月明细（柱状图在页面下方，先滚动到可见）
      final bar = find.byKey(const ValueKey('bar-1'));
      var scrolls = 0;
      while (bar.evaluate().isEmpty && scrolls < 8) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -260));
        await tester.pumpAndSettle();
        scrolls++;
      }
      expect(bar, findsOneWidget);
      await tester.tap(bar);
      await tester.pumpAndSettle();
      expect(find.text('1 月明细'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 点遮罩关闭弹窗
      await tester.tapAt(const Offset(180, 40));
      await tester.pumpAndSettle();
      expect(find.text('1 月明细'), findsNothing);

      await db.close();
    }
    tester.view.reset();
  });
}
