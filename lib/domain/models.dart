import '../data/database.dart';

enum UtilityKind { electric, water, gas, property, heat }

UtilityKind utilityKindFromId(String id) {
  for (final kind in UtilityKind.values) {
    if (kind.name == id) return kind;
  }
  return UtilityKind.electric;
}

enum IntervalStatus { real, estimated, ongoing }

extension IntervalStatusLabel on IntervalStatus {
  String get label => switch (this) {
        IntervalStatus.real => '当月完整',
        IntervalStatus.estimated => '跨月分摊',
        IntervalStatus.ongoing => '本月进行中',
      };
}

class BalanceInterval {
  const BalanceInterval({
    required this.start,
    required this.end,
    required this.deduction,
    required this.recharge,
    required this.days,
    required this.status,
  });

  final DateTime start;
  final DateTime end;
  final double deduction;
  final double recharge;
  final int days;
  final IntervalStatus status;
}

class AccountBalanceInfo {
  const AccountBalanceInfo({
    required this.account,
    required this.balance,
    required this.lastDate,
    required this.dailyAverage,
    required this.daysLeft,
  });

  final AccountRow account;
  final double balance;
  final DateTime? lastDate;
  final double dailyAverage;
  final double? daysLeft;

  bool get hasData => lastDate != null;
}

class KindBalance {
  const KindBalance({
    required this.kind,
    required this.balance,
    required this.dailyAverage,
    required this.daysLeft,
    required this.accountIds,
  });

  final UtilityKind kind;
  final double balance;
  final double dailyAverage;
  final double? daysLeft;
  final List<String> accountIds;
}

class MonthlySummary {
  const MonthlySummary({
    required this.total,
    required this.byKind,
    required this.previousTotal,
    required this.previousByKind,
    required this.elapsedDays,
    required this.previousDays,
  });

  final double total;
  final Map<UtilityKind, double> byKind;
  final double previousTotal;
  final Map<UtilityKind, double> previousByKind;
  final int elapsedDays;
  final int previousDays;

  double get dailyAverage => elapsedDays <= 0 ? 0 : total / elapsedDays;

  double get previousDailyAverage =>
      previousDays <= 0 ? 0 : previousTotal / previousDays;

  double? get dailyDeltaPercent {
    if (previousDailyAverage <= 0) return null;
    return (dailyAverage - previousDailyAverage) / previousDailyAverage * 100;
  }
}

enum ReminderSeverity { warning, due, overdue }

class ReminderItem {
  const ReminderItem({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.severity,
    this.billId,
  });

  final UtilityKind kind;
  final String title;
  final String subtitle;
  final ReminderSeverity severity;

  /// 若这条提醒来自某张账单，记录账单 id，便于点击后直达缴费。
  final int? billId;
}

enum BillStatus { paid, partial, unpaid, overdue }

extension BillStatusLabel on BillStatus {
  String get label => switch (this) {
        BillStatus.paid => '已缴清',
        BillStatus.partial => '部分缴纳',
        BillStatus.unpaid => '待缴',
        BillStatus.overdue => '逾期',
      };
}

class BillInfo {
  const BillInfo({
    required this.bill,
    required this.account,
    required this.propertyName,
    required this.paid,
    required this.remaining,
    required this.overdueDays,
    required this.status,
  });

  final BillRow bill;
  final AccountRow account;
  final String propertyName;
  final double paid;
  final double remaining;
  final int overdueDays;
  final BillStatus status;

  UtilityKind get kind => utilityKindFromId(account.kind);

  bool get canPay => remaining > 0.5;
}

/// 单月报表：消耗费用（权责发生制）与实付（现金流）。
class MonthReport {
  const MonthReport({
    required this.month,
    required this.expense,
    required this.expenseByKind,
    required this.previousExpense,
    required this.paid,
    required this.paidByKind,
    required this.recharge,
    required this.billPayment,
    required this.paymentCount,
  });

  final DateTime month;

  /// 归属本月的消耗费用。
  final double expense;
  final Map<UtilityKind, double> expenseByKind;

  /// 上月消耗，用于对比。
  final double previousExpense;

  /// 本月实付 = 充值 + 账单缴费。
  final double paid;
  final Map<UtilityKind, double> paidByKind;
  final double recharge;
  final double billPayment;
  final int paymentCount;

  /// 每日消耗，按本月已过天数（整月则按整月天数）折算。
  double dailyAverage(int days) => days <= 0 ? 0 : expense / days;
}

/// 月度趋势中的一个点。
class MonthExpensePoint {
  const MonthExpensePoint({required this.month, required this.total});

  final DateTime month;
  final double total;
}

/// 年度报表：把 12 个月的结果汇总，并保留逐月明细。
class YearReport {
  const YearReport({
    required this.year,
    required this.months,
    required this.expense,
    required this.expenseByKind,
    required this.previousExpense,
    required this.paid,
    required this.paidByKind,
    required this.recharge,
    required this.billPayment,
    required this.paymentCount,
  });

  final int year;

  /// 已发生的月份（未来月份不含在内）。
  final List<MonthReport> months;

  final double expense;
  final Map<UtilityKind, double> expenseByKind;

  /// 去年全年消耗。
  final double previousExpense;

  final double paid;
  final Map<UtilityKind, double> paidByKind;
  final double recharge;
  final double billPayment;
  final int paymentCount;

  bool get isEmpty => months.isEmpty;
}
