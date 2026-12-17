import 'dart:math' as math;

import '../data/database.dart';
import 'models.dart';
import 'money.dart';

/// 纯计算层：不依赖 Flutter，便于单元测试。
class LedgerCalc {
  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  static int daysBetween(DateTime a, DateTime b) =>
      dateOnly(b).difference(dateOnly(a)).inDays;

  static bool sameMonth(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month;

  static int daysInMonth(DateTime d) => DateTime(d.year, d.month + 1, 0).day;

  static List<SnapshotRow> snapshotsFor(LedgerData data, String accountId) {
    final rows = data.snapshots.where((s) => s.accountId == accountId).toList();
    rows.sort((a, b) => a.date.compareTo(b.date));
    return rows;
  }

  static List<PaymentRow> rechargesFor(LedgerData data, String accountId) {
    return data.payments
        .where((p) => p.accountId == accountId && p.type == 'recharge')
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
  }

  /// 两个相邻快照之间构成一个计费区间。
  /// 区间扣费 = 期初余额 + 期间充值 − 期末余额。
  static List<BalanceInterval> intervalsFor(
    LedgerData data,
    String accountId,
    DateTime today,
  ) {
    final snapshots = snapshotsFor(data, accountId);
    final recharges = rechargesFor(data, accountId);
    final intervals = <BalanceInterval>[];

    for (var i = 0; i + 1 < snapshots.length; i++) {
      final start = snapshots[i];
      final end = snapshots[i + 1];
      final days = daysBetween(start.date, end.date);
      if (days <= 0) continue;

      final startDay = dateOnly(start.date);
      final endDay = dateOnly(end.date);
      var recharge = 0.0;
      for (final payment in recharges) {
        final day = dateOnly(payment.date);
        if (day.isAfter(startDay) && !day.isAfter(endDay)) {
          recharge += payment.amount;
        }
      }

      final deduction = start.balance + recharge - end.balance;
      final isLatest = i == snapshots.length - 2;
      final ongoing = isLatest && sameMonth(end.date, today);
      final crossMonth = !sameMonth(start.date, end.date);

      intervals.add(
        BalanceInterval(
          start: startDay,
          end: endDay,
          deduction: deduction,
          recharge: recharge,
          days: days,
          status: ongoing
              ? IntervalStatus.ongoing
              : crossMonth
                  ? IntervalStatus.estimated
                  : IntervalStatus.real,
        ),
      );
    }
    return intervals;
  }

  static AccountBalanceInfo balanceInfo(
    LedgerData data,
    AccountRow account,
    DateTime today,
  ) {
    final snapshots = snapshotsFor(data, account.id);
    if (snapshots.isEmpty) {
      return AccountBalanceInfo(
        account: account,
        balance: 0,
        lastDate: null,
        dailyAverage: 0,
        daysLeft: null,
      );
    }

    final intervals = intervalsFor(data, account.id, today);
    final lastInterval = intervals.isEmpty ? null : intervals.last;
    final dailyAverage = lastInterval == null || lastInterval.days <= 0
        ? 0.0
        : math.max(0.0, lastInterval.deduction) / lastInterval.days;
    final latest = snapshots.last;
    var balance = latest.balance;
    // 最后一次快照之后充进去的钱要加回余额，否则充完值余额不涨。
    for (final payment in data.payments) {
      if (payment.accountId != account.id || payment.type != 'recharge') continue;
      if (payment.date.isAfter(latest.date)) balance += payment.amount;
    }
    final daysLeft = dailyAverage > 0
        ? math.max(0.0, balance) / dailyAverage
        : null;

    return AccountBalanceInfo(
      account: account,
      balance: balance,
      lastDate: dateOnly(snapshots.last.date),
      dailyAverage: dailyAverage,
      daysLeft: daysLeft,
    );
  }

  static List<KindBalance> balancesByKind(
    LedgerData data,
    String? propertyId,
    DateTime today,
  ) {
    final result = <KindBalance>[];

    for (final kind in const [
      UtilityKind.electric,
      UtilityKind.water,
      UtilityKind.gas,
    ]) {
      final accounts = data.accounts
          .where((a) =>
              a.kind == kind.name &&
              a.settlementMode == 'prepaid' &&
              (propertyId == null || a.propertyId == propertyId))
          .toList();
      if (accounts.isEmpty) {
        result.add(KindBalance(
          kind: kind,
          balance: 0,
          dailyAverage: 0,
          daysLeft: null,
          accountIds: const [],
        ));
        continue;
      }

      var balance = 0.0;
      var daily = 0.0;
      for (final account in accounts) {
        final info = balanceInfo(data, account, today);
        balance += info.balance;
        daily += info.dailyAverage;
      }

      result.add(
        KindBalance(
          kind: kind,
          balance: balance,
          dailyAverage: daily,
          daysLeft: daily > 0 ? math.max(0, balance) / daily : null,
          accountIds: accounts.map((a) => a.id).toList(),
        ),
      );
    }
    return result;
  }

  static double billPaid(LedgerData data, BillRow bill) {
    var paid = 0.0;
    for (final allocation in data.allocations) {
      if (allocation.billId == bill.id) paid += allocation.amount;
    }
    return paid;
  }

  static double billRemaining(LedgerData data, BillRow bill) =>
      math.max(0.0, bill.amountDue - billPaid(data, bill));

  /// 某套房的账单，未缴/逾期排前面，已缴清排最后。
  static List<BillInfo> billsFor(
    LedgerData data,
    String propertyId,
    DateTime today,
  ) {
    final accountsById = {for (final a in data.accounts) a.id: a};
    final propertiesById = {for (final p in data.properties) p.id: p};
    final result = <BillInfo>[];

    for (final bill in data.bills) {
      final account = accountsById[bill.accountId];
      if (account == null || account.propertyId != propertyId) continue;

      final paid = billPaid(data, bill);
      final remaining = billRemaining(data, bill);
      final overdueDays = daysBetween(dateOnly(bill.dueDate), today);

      final BillStatus status;
      if (remaining <= 0.5) {
        status = BillStatus.paid;
      } else if (paid > 0.5) {
        status = BillStatus.partial;
      } else if (overdueDays > 0) {
        status = BillStatus.overdue;
      } else {
        status = BillStatus.unpaid;
      }

      result.add(
        BillInfo(
          bill: bill,
          account: account,
          propertyName: propertiesById[propertyId]?.name ?? '',
          paid: paid,
          remaining: remaining,
          overdueDays: overdueDays,
          status: status,
        ),
      );
    }

    result.sort((a, b) {
      final aDone = a.status == BillStatus.paid ? 1 : 0;
      final bDone = b.status == BillStatus.paid ? 1 : 0;
      if (aDone != bDone) return aDone.compareTo(bDone);
      if (aDone == 1) return b.bill.dueDate.compareTo(a.bill.dueDate);
      return a.bill.dueDate.compareTo(b.bill.dueDate);
    });
    return result;
  }

  /// 归属到 [rangeStart, rangeEndExclusive) 的消耗费用（权责发生制）。
  static Map<UtilityKind, double> expenseByKind(
    LedgerData data,
    String? propertyId,
    DateTime rangeStart,
    DateTime rangeEndExclusive,
    DateTime today,
  ) {
    final result = {for (final kind in UtilityKind.values) kind: 0.0};

    bool inScope(AccountRow account) =>
        propertyId == null || account.propertyId == propertyId;

    for (final account in data.accounts) {
      if (!inScope(account)) continue;

      if (account.settlementMode == 'prepaid') {
        final kind = utilityKindFromId(account.kind);
        for (final interval in intervalsFor(data, account.id, today)) {
          final overlapStart = interval.start.isAfter(rangeStart)
              ? interval.start
              : rangeStart;
          final overlapEnd = interval.end.isBefore(rangeEndExclusive)
              ? interval.end
              : rangeEndExclusive;
          final days = daysBetween(overlapStart, overlapEnd);
          if (days <= 0) continue;
          result[kind] =
              result[kind]! + interval.deduction * days / interval.days;
        }
      }
    }

    final accountsById = {for (final a in data.accounts) a.id: a};
    for (final bill in data.bills) {
      final account = accountsById[bill.accountId];
      if (account == null || !inScope(account)) continue;

      final periodStart = dateOnly(bill.periodStart);
      final periodEndExclusive =
          dateOnly(bill.periodEnd).add(const Duration(days: 1));
      final spanDays = daysBetween(periodStart, periodEndExclusive);
      if (spanDays <= 0) continue;

      final overlapStart =
          periodStart.isAfter(rangeStart) ? periodStart : rangeStart;
      final overlapEnd = periodEndExclusive.isBefore(rangeEndExclusive)
          ? periodEndExclusive
          : rangeEndExclusive;
      final days = daysBetween(overlapStart, overlapEnd);
      if (days <= 0) continue;

      final kind = utilityKindFromId(account.kind);
      result[kind] = result[kind]! + bill.amountDue * days / spanDays;
    }

    return result;
  }

  /// 单月报表：消耗费用按账期归属，实付按付款发生日归属。
  static MonthReport monthReport(
    LedgerData data,
    String? propertyId,
    DateTime month,
    DateTime today,
  ) {
    final start = DateTime(month.year, month.month, 1);
    final monthEnd = DateTime(month.year, month.month + 1, 1);
    // 当月只统计到今天：否则账期覆盖整月的账单（物业费、采暖季等）
    // 会把本月剩余天数也摊进来，比总览的「本月居住支出」多出一截。
    final todayEnd = dateOnly(today).add(const Duration(days: 1));
    final end = monthEnd.isAfter(todayEnd) && todayEnd.isAfter(start)
        ? todayEnd
        : monthEnd;

    final byKind = expenseByKind(data, propertyId, start, end, today);
    final previous = expenseByKind(
      data,
      propertyId,
      DateTime(month.year, month.month - 1, 1),
      start,
      today,
    );

    final accountsById = {for (final a in data.accounts) a.id: a};
    final paidByKind = {for (final kind in UtilityKind.values) kind: 0.0};
    var recharge = 0.0;
    var billPayment = 0.0;
    var paymentCount = 0;

    for (final payment in data.payments) {
      final account = accountsById[payment.accountId];
      if (account == null) continue;
      if (propertyId != null && account.propertyId != propertyId) continue;
      if (payment.type != 'recharge' && payment.type != 'bill_payment') {
        continue;
      }

      final day = dateOnly(payment.date);
      if (day.isBefore(start) || !day.isBefore(end)) continue;

      final kind = utilityKindFromId(account.kind);
      paidByKind[kind] = paidByKind[kind]! + payment.amount;
      if (payment.type == 'recharge') {
        recharge += payment.amount;
      } else {
        billPayment += payment.amount;
      }
      paymentCount++;
    }

    return MonthReport(
      month: start,
      expense: byKind.values.fold(0.0, (sum, value) => sum + value),
      expenseByKind: byKind,
      previousExpense: previous.values.fold(0.0, (sum, value) => sum + value),
      paid: recharge + billPayment,
      paidByKind: paidByKind,
      recharge: recharge,
      billPayment: billPayment,
      paymentCount: paymentCount,
    );
  }

  /// 年度报表：逐月汇总，未来月份不参与统计。
  static YearReport yearReport(
    LedgerData data,
    String? propertyId,
    int year,
    DateTime today,
  ) {
    final currentMonth = DateTime(today.year, today.month, 1);
    final months = <MonthReport>[];
    for (var month = 1; month <= 12; month++) {
      final start = DateTime(year, month, 1);
      if (start.isAfter(currentMonth)) break;
      months.add(monthReport(data, propertyId, start, today));
    }

    var previousExpense = 0.0;
    for (var month = 1; month <= 12; month++) {
      previousExpense +=
          monthReport(data, propertyId, DateTime(year - 1, month, 1), today)
              .expense;
    }

    final expenseByKind = {for (final kind in UtilityKind.values) kind: 0.0};
    final paidByKind = {for (final kind in UtilityKind.values) kind: 0.0};
    var expense = 0.0;
    var paid = 0.0;
    var recharge = 0.0;
    var billPayment = 0.0;
    var paymentCount = 0;

    for (final month in months) {
      expense += month.expense;
      paid += month.paid;
      recharge += month.recharge;
      billPayment += month.billPayment;
      paymentCount += month.paymentCount;
      for (final kind in UtilityKind.values) {
        expenseByKind[kind] =
            expenseByKind[kind]! + (month.expenseByKind[kind] ?? 0);
        paidByKind[kind] = paidByKind[kind]! + (month.paidByKind[kind] ?? 0);
      }
    }

    return YearReport(
      year: year,
      months: months,
      expense: expense,
      expenseByKind: expenseByKind,
      previousExpense: previousExpense,
      paid: paid,
      paidByKind: paidByKind,
      recharge: recharge,
      billPayment: billPayment,
      paymentCount: paymentCount,
    );
  }

  /// 以 [month] 为最新一个月，往前取 [count] 个月的消耗费用。
  static List<MonthExpensePoint> expenseSeries(
    LedgerData data,
    String? propertyId,
    DateTime month, {
    int count = 6,
    required DateTime today,
  }) {
    final points = <MonthExpensePoint>[];
    for (var offset = count - 1; offset >= 0; offset--) {
      final start = DateTime(month.year, month.month - offset, 1);
      points.add(
        MonthExpensePoint(
          month: start,
          total: monthReport(data, propertyId, start, today).expense,
        ),
      );
    }
    return points;
  }

  static MonthlySummary monthlySummary(
    LedgerData data,
    String? propertyId,
    DateTime today,
  ) {
    final todayDay = dateOnly(today);
    final monthStart = DateTime(today.year, today.month, 1);
    final rangeEnd = todayDay.add(const Duration(days: 1));
    final previousStart = DateTime(today.year, today.month - 1, 1);
    final previousEnd = DateTime(today.year, today.month, 1);

    final byKind =
        expenseByKind(data, propertyId, monthStart, rangeEnd, today);
    final previousByKind = expenseByKind(
      data,
      propertyId,
      previousStart,
      previousEnd,
      today,
    );

    return MonthlySummary(
      total: byKind.values.fold(0.0, (sum, value) => sum + value),
      byKind: byKind,
      previousTotal:
          previousByKind.values.fold(0.0, (sum, value) => sum + value),
      previousByKind: previousByKind,
      elapsedDays: daysBetween(monthStart, rangeEnd),
      previousDays: daysBetween(previousStart, previousEnd),
    );
  }

  static List<ReminderItem> reminders(
    LedgerData data,
    String? propertyId,
    DateTime today,
  ) {
    final items = <ReminderItem>[];

    for (final account in data.accounts) {
      if (account.settlementMode != 'prepaid') continue;
      if (propertyId != null && account.propertyId != propertyId) continue;

      final info = balanceInfo(data, account, today);
      if (!info.hasData) continue;

      final days = info.daysLeft;
      final threshold = account.lowBalanceThreshold ?? 0;
      if (days != null && days <= 10) {
        items.add(
          ReminderItem(
            kind: utilityKindFromId(account.kind),
            title: '${account.name}可用天数偏低',
            subtitle:
                '余额 ${yuan(info.balance)} · 预计可用 ${days.floor()} 天',
            severity: ReminderSeverity.warning,
          ),
        );
      } else if (threshold > 0 && info.balance <= threshold) {
        items.add(
          ReminderItem(
            kind: utilityKindFromId(account.kind),
            title: '${account.name}余额低于阈值',
            subtitle: '余额 ${yuan(info.balance)} · 阈值 ${yuan(threshold)}',
            severity: ReminderSeverity.warning,
          ),
        );
      }
    }

    final accountsById = {for (final a in data.accounts) a.id: a};
    for (final bill in data.bills) {
      final account = accountsById[bill.accountId];
      if (account == null) continue;
      if (propertyId != null && account.propertyId != propertyId) continue;

      final remaining = billRemaining(data, bill);
      if (remaining <= 0.5) continue;

      final dueDay = dateOnly(bill.dueDate);
      final overdueDays = daysBetween(dueDay, today);
      final overdue = overdueDays > 0;

      items.add(
        ReminderItem(
          kind: utilityKindFromId(account.kind),
          title: bill.title,
          subtitle: overdue
              ? '待缴 ${yuan(remaining)} · 已逾期 $overdueDays 天'
              : '待缴 ${yuan(remaining)} · ${monthDayCn(dueDay)}到期',
          severity: overdue ? ReminderSeverity.overdue : ReminderSeverity.due,
          billId: bill.id,
        ),
      );
    }

    items.sort((a, b) {
      final bySeverity = a.severity.index.compareTo(b.severity.index);
      if (bySeverity != 0) return bySeverity;
      return a.title.compareTo(b.title);
    });
    return items;
  }

  /// 抄表校准：根据最近一次读数和本次读数估算用量。
  static ReadingRow? lastReading(LedgerData data, String accountId) {
    ReadingRow? latest;
    for (final reading in data.readings) {
      if (reading.accountId != accountId) continue;
      if (latest == null || reading.date.isAfter(latest.date)) {
        latest = reading;
      }
    }
    return latest;
  }
}
