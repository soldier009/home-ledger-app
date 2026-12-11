// ignore_for_file: avoid_print
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_ledger_app/data/database.dart';
import 'package:home_ledger_app/data/seed.dart';
import 'package:home_ledger_app/domain/calc.dart';

void main() {
  test('对比总览与报表的本月消耗', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);
    final data = await db.loadAll();
    final today = DateTime.now();
    final month = DateTime(today.year, today.month, 1);

    final accountsById = {for (final a in data.accounts) a.id: a};

    for (final property in data.properties) {
      final summary = LedgerCalc.monthlySummary(data, property.id, today);
      final report = LedgerCalc.monthReport(data, property.id, month, today);
      print('=== ${property.name} (${property.id})');
      print('总览=${summary.total.toStringAsFixed(2)}  '
          '报表=${report.expense.toStringAsFixed(2)}  '
          '差=${(report.expense - summary.total).toStringAsFixed(2)}');

      final nextMonth = DateTime(today.year, today.month + 1, 1);
      for (final bill in data.bills) {
        final account = accountsById[bill.accountId];
        if (account == null || account.propertyId != property.id) continue;
        final start =
            DateTime(bill.periodStart.year, bill.periodStart.month, bill.periodStart.day);
        final end = DateTime(bill.periodEnd.year, bill.periodEnd.month, bill.periodEnd.day)
            .add(const Duration(days: 1));
        final span = LedgerCalc.daysBetween(start, end);
        if (span <= 0) continue;
        // 本月内、今天之后、账期覆盖的天数
        final futureStart = DateTime(today.year, today.month, today.day + 1);
        final overlapStart = start.isAfter(futureStart) ? start : futureStart;
        final overlapEnd = end.isBefore(nextMonth) ? end : nextMonth;
        final futureDays = LedgerCalc.daysBetween(overlapStart, overlapEnd);
        final monthOverlapStart = start.isAfter(month) ? start : month;
        final monthOverlapEnd = end.isBefore(nextMonth) ? end : nextMonth;
        final monthDays = LedgerCalc.daysBetween(monthOverlapStart, monthOverlapEnd);
        if (monthDays <= 0) continue;
        final futureAmount = bill.amountDue * futureDays / span;
        print('  账单 ${bill.title} 账期 ${start.toString().substring(0, 10)}~'
            '${bill.periodEnd.toString().substring(0, 10)} '
            '金额=${bill.amountDue.toStringAsFixed(2)} '
            '本月摊=${(bill.amountDue * monthDays / span).toStringAsFixed(2)} '
            '未来天数=$futureDays 未来摊=${futureAmount.toStringAsFixed(2)}');
      }
    }

    await db.close();
  });
}
