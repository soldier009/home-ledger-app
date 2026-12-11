import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/providers.dart';
import '../../domain/calc.dart';
import '../../domain/models.dart';
import '../../domain/money.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'history_screen.dart';

/// 报表：两张口径不同的表。
/// 消耗费用＝按账期归属（权责发生制），实付统计＝按付款日期（现金流）。
class ReportScreen extends ConsumerStatefulWidget {
  const ReportScreen({super.key});

  @override
  ConsumerState<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends ConsumerState<ReportScreen> {
  int _tab = 0;
  bool _yearMode = false;
  late DateTime _month = _monthOf(DateTime.now());

  static DateTime _monthOf(DateTime date) => DateTime(date.year, date.month, 1);

  bool get _isCurrentMonth =>
      _month.year == DateTime.now().year && _month.month == DateTime.now().month;

  bool get _isCurrentYear => _month.year == DateTime.now().year;

  void _shiftMonth(int delta) {
    final next = DateTime(_month.year, _month.month + delta, 1);
    if (next.isAfter(_monthOf(DateTime.now()))) return;
    setState(() => _month = next);
  }

  void _shiftYear(int delta) {
    final next = DateTime(_month.year + delta, _month.month, 1);
    if (next.year > DateTime.now().year) return;
    setState(() => _month = next);
  }

  @override
  Widget build(BuildContext context) {
    final ledger = ref.watch(ledgerProvider);
    final propertyId = ref.watch(propertyFilterProvider);

    return Scaffold(
      backgroundColor: AppColors.paper,
      body: SafeArea(
        bottom: false,
        child: ledger.when(
          loading: () => const Center(
            child: CircularProgressIndicator(color: AppColors.green),
          ),
          error: (error, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                '数据加载失败\n$error',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: AppColors.sub),
              ),
            ),
          ),
          data: (data) => _buildBody(data, propertyId),
        ),
      ),
    );
  }

  Widget _buildBody(LedgerData data, String? propertyId) {
    final today = DateTime.now();
    final report = _yearMode
        ? null
        : LedgerCalc.monthReport(data, propertyId, _month, today);
    final yearReport = _yearMode
        ? LedgerCalc.yearReport(data, propertyId, _month.year, today)
        : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 110),
      children: [
        _header(),
        const SizedBox(height: 10),
        PropertyChips(
          properties: data.properties.where((p) => !p.archived).toList(),
          selected: propertyId,
          onSelect: (value) =>
              ref.read(propertyFilterProvider.notifier).select(value),
        ),
        const SizedBox(height: 12),
        SegmentedTabs(
          labels: const ['消耗费用', '实付统计'],
          index: _tab,
          onChanged: (value) => setState(() => _tab = value),
        ),
        const SizedBox(height: 12),
        if (_tab == 0)
          ...(_yearMode
              ? _yearExpenseTab(yearReport!, today)
              : _expenseTab(data, propertyId, report!, today))
        else
          ...(_yearMode
              ? _yearPaidTab(yearReport!)
              : _paidTab(data, propertyId, report!)),
      ],
    );
  }

  Widget _header() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const Text(
          '报表',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        const Spacer(),
        _modeToggle(),
        const SizedBox(width: 6),
        _monthSwitcher(),
      ],
    );
  }

  Widget _modeToggle() {
    const labels = ['月', '年'];
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: const Color(0xFFEFEDE8),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < labels.length; i++)
            GestureDetector(
              onTap: () => setState(() => _yearMode = i == 1),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: (_yearMode ? 1 : 0) == i
                      ? AppColors.card
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  labels[i],
                  style: TextStyle(
                    fontSize: 10,
                    color: (_yearMode ? 1 : 0) == i
                        ? AppColors.green
                        : const Color(0xFF6D6A64),
                    fontWeight: (_yearMode ? 1 : 0) == i
                        ? FontWeight.w700
                        : FontWeight.w400,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _monthSwitcher() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _arrow(
            Icons.chevron_left_rounded,
            _yearMode ? () => _shiftYear(-1) : () => _shiftMonth(-1),
          ),
          GestureDetector(
            key: const ValueKey('report-period'),
            onTap: _yearMode ? _pickYear : _pickMonth,
            behavior: HitTestBehavior.opaque,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _yearMode ? '${_month.year}年' : monthLabelCn(_month),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(width: 1),
                const Icon(
                  Icons.expand_more_rounded,
                  size: 13,
                  color: Color(0xFF9C978F),
                ),
              ],
            ),
          ),
          _arrow(
            Icons.chevron_right_rounded,
            _yearMode
                ? (_isCurrentYear ? null : () => _shiftYear(1))
                : (_isCurrentMonth ? null : () => _shiftMonth(1)),
          ),
        ],
      ),
    );
  }

  Widget _arrow(IconData icon, VoidCallback? onTap) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Icon(
          icon,
          size: 18,
          color: onTap == null ? const Color(0xFFD4D0C9) : const Color(0xFF45423D),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ 期间选择

  Future<void> _pickMonth() async {
    final now = DateTime.now();
    var year = _month.year;
    final picked = await showModalBottomSheet<DateTime>(
      context: context,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  '选择月份',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _sheetArrow(
                      Icons.chevron_left_rounded,
                      () => setSheetState(() => year -= 1),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Text(
                        '$year年',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    _sheetArrow(
                      Icons.chevron_right_rounded,
                      year >= now.year
                          ? null
                          : () => setSheetState(() => year += 1),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var month = 1; month <= 12; month++)
                      _monthCell(year, month, now, sheetContext),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (picked != null) {
      setState(() => _month = DateTime(picked.year, picked.month, 1));
    }
  }

  Widget _monthCell(
    int year,
    int month,
    DateTime now,
    BuildContext sheetContext,
  ) {
    final enabled = year < now.year || (year == now.year && month <= now.month);
    final selected = _month.year == year && _month.month == month;
    return GestureDetector(
      key: ValueKey('pick-month-$month'),
      onTap: enabled
          ? () => Navigator.of(sheetContext).pop(DateTime(year, month, 1))
          : null,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 66,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? AppColors.green
              : (enabled ? AppColors.paper : const Color(0xFFF4F2EE)),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? AppColors.green : AppColors.line),
        ),
        child: Text(
          '$month月',
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected
                ? Colors.white
                : (enabled ? AppColors.ink : const Color(0xFFC2BDB4)),
          ),
        ),
      ),
    );
  }

  Future<void> _pickYear() async {
    final now = DateTime.now();
    final years = [for (var y = now.year; y >= now.year - 4; y--) y];
    final picked = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            const Text(
              '选择年份',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            for (final year in years)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(sheetContext).pop(year),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: AppColors.lineSoft)),
                  ),
                  child: Row(
                    children: [
                      Text('$year年', style: const TextStyle(fontSize: 12.5)),
                      const Spacer(),
                      if (_month.year == year)
                        const Icon(
                          Icons.check_rounded,
                          size: 16,
                          color: AppColors.green2,
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (picked != null) {
      setState(() => _month = DateTime(picked, _month.month, 1));
    }
  }

  Widget _sheetArrow(IconData icon, VoidCallback? onTap) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(
          icon,
          size: 18,
          color: onTap == null ? const Color(0xFFD4D0C9) : const Color(0xFF45423D),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ 消耗费用

  List<Widget> _expenseTab(
    LedgerData data,
    String? propertyId,
    MonthReport report,
    DateTime today,
  ) {
    final monthDays = LedgerCalc.daysInMonth(_month);
    final elapsed = _isCurrentMonth ? math.min(today.day, monthDays) : monthDays;
    final previousMonthDays =
        LedgerCalc.daysInMonth(DateTime(_month.year, _month.month - 1, 1));

    final daily = report.expense / math.max(1, elapsed);
    final previousDaily = report.previousExpense / math.max(1, previousMonthDays);
    final deltaPercent =
        previousDaily <= 0 ? null : (daily - previousDaily) / previousDaily * 100;

    final series = LedgerCalc.expenseSeries(
      data,
      propertyId,
      _month,
      today: today,
    );

    return [
      AppCard(
        padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isCurrentMonth ? '本月消耗 · 截至今日' : '当月消耗',
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: AppColors.sub,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        yuan(report.expense),
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.8,
                          color: AppColors.ink,
                        ),
                      ),
                    ],
                  ),
                ),
                _deltaBadge(deltaPercent),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '日均 ${yuan(daily)} · 上月日均 ${yuan(previousDaily)}',
              style: const TextStyle(fontSize: 10, color: AppColors.sub),
            ),
          ],
        ),
      ),
      SectionHeader(title: '费用构成', trailing: _hint('按账期归属')),
      _kindBars(report.expenseByKind, report.expense, emptyHint: '本月还没有可归属的消耗'),
      SectionHeader(
        title: '近 6 个月',
        trailing: _hint(
          _isCurrentMonth ? '点柱子看明细 · 本月为截至今日' : '点柱子看明细',
        ),
      ),
      _trend(series, data, propertyId),
      const SizedBox(height: 6),
      const Text(
        '消耗费用把区间扣费按天摊到各月：余额快照跨月时按天数折算，账单按账期天数折算，'
        '所以它和「实付」不会相等。',
        style: TextStyle(fontSize: 9, color: Color(0xFFA19D96), height: 1.6),
      ),
    ];
  }

  Widget _deltaBadge(double? percent) {
    if (percent == null) {
      return const SizedBox.shrink();
    }
    final up = percent >= 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: up ? AppColors.redSoft : AppColors.greenSoft,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        '日均 ${up ? '+' : ''}${percent.toStringAsFixed(0)}%',
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w700,
          color: up ? AppColors.red : AppColors.green2,
        ),
      ),
    );
  }

  // ------------------------------------------------------------ 年度视图

  static int _daysInYear(int year) =>
      DateTime(year + 1, 1, 1).difference(DateTime(year, 1, 1)).inDays;

  List<Widget> _yearExpenseTab(YearReport report, DateTime today) {
    final yearDays = _daysInYear(report.year);
    final elapsed = _isCurrentYear
        ? LedgerCalc.daysBetween(
              DateTime(report.year, 1, 1),
              LedgerCalc.dateOnly(today),
            ) +
            1
        : yearDays;
    final daily = report.expense / math.max(1, elapsed);
    final previousDaily = report.previousExpense / math.max(1, yearDays);
    final deltaPercent =
        previousDaily <= 0 ? null : (daily - previousDaily) / previousDaily * 100;

    return [
      AppCard(
        padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isCurrentYear ? '全年消耗 · 截至今日' : '全年消耗',
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: AppColors.sub,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        yuan(report.expense),
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.8,
                          color: AppColors.ink,
                        ),
                      ),
                    ],
                  ),
                ),
                _deltaBadge(deltaPercent),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '日均 ${yuan(daily)} · 去年日均 ${yuan(previousDaily)}'
              ' · 去年全年 ${yuan(report.previousExpense)}',
              style: const TextStyle(fontSize: 10, color: AppColors.sub),
            ),
          ],
        ),
      ),
      SectionHeader(title: '费用构成', trailing: _hint('${report.year}年')),
      _kindBars(
        report.expenseByKind,
        report.expense,
        emptyHint: '今年还没有可归属的消耗',
      ),
      SectionHeader(
        title: '逐月消耗',
        trailing: _hint(
          _isCurrentYear ? '点柱子看明细 · 灰色为未到月份' : '点柱子看明细',
        ),
      ),
      _yearTrend(report),
      SectionHeader(title: '按月明细', trailing: _hint('消耗 / 实付')),
      _monthTable(report),
      const SizedBox(height: 6),
      const Text(
        '年度数字由各月汇总而来，跨月区间仍按天摊到各月，所以全年合计与全年实付不一致。',
        style: TextStyle(fontSize: 9, color: Color(0xFFA19D96), height: 1.6),
      ),
    ];
  }

  List<Widget> _yearPaidTab(YearReport report) {
    return [
      AppCard(
        padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${report.year}年实付 · 按付款日期',
              style: const TextStyle(fontSize: 10.5, color: AppColors.sub),
            ),
            const SizedBox(height: 5),
            Text(
              yuan(report.paid),
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.8,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _paidSplit('预存充值', report.recharge, AppColors.green2),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _paidSplit('账单缴费', report.billPayment, AppColors.purple),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '共 ${report.paymentCount} 笔',
              style: const TextStyle(fontSize: 9, color: Color(0xFFA19D96)),
            ),
          ],
        ),
      ),
      SectionHeader(title: '实付与消耗的差', trailing: _hint('口径不同')),
      _diffCard(report.paid, report.expense),
      SectionHeader(title: '按类别', trailing: _hint('全年实付')),
      _kindBars(
        report.paidByKind,
        report.paid,
        emptyHint: '今年还没有付款记录',
      ),
      SectionHeader(title: '按月明细', trailing: _hint('消耗 / 实付')),
      _monthTable(report),
      const SizedBox(height: 6),
      const Text(
        '充值是预存、账单是后付，两者都算实付；年度看的是这一年实际支出多少钱。',
        style: TextStyle(fontSize: 9, color: Color(0xFFA19D96), height: 1.6),
      ),
    ];
  }

  Widget _yearTrend(YearReport report) {
    final byMonth = {for (final m in report.months) m.month.month: m};
    var maxValue = 0.0;
    for (final month in report.months) {
      maxValue = math.max(maxValue, month.expense);
    }
    final safeMax = maxValue <= 0 ? 1.0 : maxValue;
    final nowMonth = DateTime.now().month;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
      child: SizedBox(
        height: 92,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var month = 1; month <= 12; month++)
              Expanded(
                child: GestureDetector(
                  key: ValueKey('bar-$month'),
                  behavior: HitTestBehavior.opaque,
                  onTap: byMonth[month] == null
                      ? null
                      : () => _showMonthDetail(byMonth[month]!),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        height:
                            6 + 54 * ((byMonth[month]?.expense ?? 0) / safeMax),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          color: byMonth[month] == null
                              ? AppColors.lineSoft
                              : (_isCurrentYear && month == nowMonth)
                                  ? AppColors.green
                                  : AppColors.greenSoft,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '$month',
                        style: TextStyle(
                          fontSize: 8,
                          color: byMonth[month] == null
                              ? const Color(0xFFC9C4BA)
                              : (_isCurrentYear && month == nowMonth)
                                  ? AppColors.ink
                                  : AppColors.sub,
                          fontWeight: (_isCurrentYear && month == nowMonth)
                              ? FontWeight.w700
                              : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 点柱子弹出的当月明细。
  Future<void> _showMonthDetail(MonthReport report) async {
    final kinds = UtilityKind.values
        .where((kind) => (report.expenseByKind[kind] ?? 0) > 0.005)
        .toList()
      ..sort(
        (a, b) => (report.expenseByKind[b] ?? 0).compareTo(
          report.expenseByKind[a] ?? 0,
        ),
      );

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '${report.month.month} 月明细',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  const Text(
                    '按账期归属',
                    style: TextStyle(fontSize: 9, color: Color(0xFFA19D96)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _detailMetric('消耗', yuan(report.expense)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: _detailMetric('实付', yuan(report.paid))),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _detailMetric('与上月', _deltaText(report)),
                  ),
                ],
              ),
              if (kinds.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final kind in kinds)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: kind.color,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          kind.label,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: AppColors.sub,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          yuan(report.expenseByKind[kind] ?? 0),
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
              ] else ...[
                const SizedBox(height: 12),
                const Text(
                  '这个月没有可归属的消耗。',
                  style: TextStyle(fontSize: 10.5, color: AppColors.sub),
                ),
              ],
              const SizedBox(height: 6),
              Text(
                '实付 ${yuan(report.paid)} − 消耗 ${yuan(report.expense)}'
                ' = ${yuan(report.paid - report.expense)}',
                style: const TextStyle(
                  fontSize: 9,
                  color: Color(0xFFA19D96),
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _deltaText(MonthReport report) {
    final previous = report.previousExpense;
    if (previous <= 0) return '—';
    final diff = (report.expense - previous) / previous * 100;
    final sign = diff >= 0 ? '+' : '';
    return '$sign${diff.toStringAsFixed(1)}%';
  }

  Widget _detailMetric(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 9, color: AppColors.sub)),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
        ),
      ],
    );
  }

  Widget _monthTable(YearReport report) {
    if (report.months.isEmpty) {
      return AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        child: Text(
          '${report.year}年还没有数据。',
          style: const TextStyle(fontSize: 10.5, color: AppColors.sub),
        ),
      );
    }

    final nowMonth = DateTime.now().month;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: const [
                Expanded(
                  flex: 3,
                  child: Text(
                    '月份',
                    style: TextStyle(fontSize: 9, color: AppColors.sub),
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Text(
                    '消耗',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 9, color: AppColors.sub),
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Text(
                    '实付',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 9, color: AppColors.sub),
                  ),
                ),
              ],
            ),
          ),
          for (final month in report.months)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.lineSoft)),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      '${month.month.month}月',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: _isCurrentYear && month.month.month == nowMonth
                            ? AppColors.ink
                            : const Color(0xFF45423D),
                        fontWeight: _isCurrentYear && month.month.month == nowMonth
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 4,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        yuan(month.expense),
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 4,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        month.paid <= 0 ? '—' : yuan(month.paid),
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF45423D),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 实付统计

  List<Widget> _paidTab(
    LedgerData data,
    String? propertyId,
    MonthReport report,
  ) {
    final lines = _paymentLines(data, propertyId);

    return [
      AppCard(
        padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '实付合计 · 按付款日期',
              style: TextStyle(fontSize: 10.5, color: AppColors.sub),
            ),
            const SizedBox(height: 5),
            Text(
              yuan(report.paid),
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.8,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _paidSplit(
                    '预存充值',
                    report.recharge,
                    AppColors.green2,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _paidSplit(
                    '账单缴费',
                    report.billPayment,
                    AppColors.purple,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      SectionHeader(title: '实付与消耗的差', trailing: _hint('口径不同')),
      _diffCard(report.paid, report.expense, unit: '本月'),
      SectionHeader(title: '按类别', trailing: _hint('本月实付')),
      _kindBars(report.paidByKind, report.paid, emptyHint: '本月还没有付款记录'),
      SectionHeader(
        title: '付款明细',
        trailing: GestureDetector(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const HistoryScreen()),
          ),
          child: Text(
            '共 ${report.paymentCount} 笔 · 全部 ›',
            style: const TextStyle(
              fontSize: 9,
              color: AppColors.green2,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
      if (lines.isEmpty)
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          child: Text(
            _isCurrentMonth ? '本月还没有付款记录。' : '这个月没有付款记录。',
            style: const TextStyle(fontSize: 10.5, color: AppColors.sub),
          ),
        )
      else
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < lines.length; i++)
                _paymentRow(lines[i], last: i == lines.length - 1),
            ],
          ),
        ),
      const SizedBox(height: 6),
      const Text(
        '充值是预存进账户的钱，缴账单是后付费的付款，两者都算「实付」，但不等于当月的消耗。',
        style: TextStyle(fontSize: 9, color: Color(0xFFA19D96), height: 1.6),
      ),
      const SizedBox(height: 4),
    ];
  }

  Widget _diffCard(double paid, double expense, {String unit = '全年'}) {
    final diff = paid - expense;
    final up = diff >= 0;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${up ? '+' : '−'}${yuan(diff.abs())}',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  color: up ? AppColors.green2 : AppColors.amber,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  up ? '$unit多付，钱变成了余额' : '$unit少付，靠之前的余额在撑',
                  style: const TextStyle(fontSize: 10, color: AppColors.sub),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            '实付 ${yuan(paid)} − 消耗 ${yuan(expense)}',
            style: const TextStyle(fontSize: 9.5, color: Color(0xFFA19D96)),
          ),
        ],
      ),
    );
  }

  Widget _paidSplit(String label, double amount, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 9, color: AppColors.sub)),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              yuan(amount),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<_PaymentLine> _paymentLines(LedgerData data, String? propertyId) {
    final accountsById = {for (final a in data.accounts) a.id: a};
    final end = DateTime(_month.year, _month.month + 1, 1);
    final lines = <_PaymentLine>[];

    for (final payment in data.payments) {
      if (payment.type != 'recharge' && payment.type != 'bill_payment') {
        continue;
      }
      final account = accountsById[payment.accountId];
      if (account == null) continue;
      if (propertyId != null && account.propertyId != propertyId) continue;

      final day = LedgerCalc.dateOnly(payment.date);
      if (day.isBefore(_month) || !day.isBefore(end)) continue;

      lines.add(
        _PaymentLine(
          date: day,
          accountName: account.name,
          kind: utilityKindFromId(account.kind),
          isRecharge: payment.type == 'recharge',
          amount: payment.amount,
        ),
      );
    }

    lines.sort((a, b) => b.date.compareTo(a.date));
    return lines;
  }

  Widget _paymentRow(_PaymentLine line, {required bool last}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: AppColors.lineSoft)),
      ),
      child: Row(
        children: [
          UtilityIcon(kind: line.kind, size: 26, iconSize: 14),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.accountName,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${mmdd(line.date)} · ${line.isRecharge ? '充值' : '缴账单'}',
                  style: const TextStyle(fontSize: 9, color: AppColors.sub),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            yuan(line.amount),
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 通用组件

  Widget _kindBars(
    Map<UtilityKind, double> byKind,
    double total, {
    required String emptyHint,
  }) {
    const order = [
      UtilityKind.property,
      UtilityKind.heat,
      UtilityKind.electric,
      UtilityKind.gas,
      UtilityKind.water,
    ];
    final rows = [
      for (final kind in order)
        if ((byKind[kind] ?? 0) > 0.5) kind,
    ];

    if (rows.isEmpty || total <= 0) {
      return AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        child: Text(
          emptyHint,
          style: const TextStyle(fontSize: 10.5, color: AppColors.sub),
        ),
      );
    }

    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
      child: Column(
        children: [
          for (final kind in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  UtilityDot(kind: kind, size: 7),
                  const SizedBox(width: 7),
                  SizedBox(
                    width: 42,
                    child: Text(
                      kind.feeLabel,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Color(0xFF45423D),
                      ),
                    ),
                  ),
                  Expanded(
                    child: _bar(
                      (byKind[kind] ?? 0) / total,
                      kind.color,
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 68,
                    child: Text(
                      yuan(byKind[kind] ?? 0),
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _bar(double ratio, Color color) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: Container(
        height: 6,
        color: AppColors.lineSoft,
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: ratio.clamp(0.02, 1.0),
          child: Container(color: color),
        ),
      ),
    );
  }

  Widget _trend(
    List<MonthExpensePoint> series,
    LedgerData data,
    String? propertyId,
  ) {
    final maxValue = series.fold<double>(0, (max, p) => math.max(max, p.total));
    final safeMax = maxValue <= 0 ? 1.0 : maxValue;
    final today = DateTime.now();

    return AppCard(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: SizedBox(
        height: 96,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final point in series)
              Expanded(
                child: GestureDetector(
                  key: ValueKey(
                    'trend-bar-${point.month.year}-${point.month.month}',
                  ),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _showMonthDetail(
                    LedgerCalc.monthReport(
                      data,
                      propertyId,
                      point.month,
                      today,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text(
                        point.total <= 0 ? '—' : yuanZero(point.total),
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: const TextStyle(
                          fontSize: 8,
                          color: AppColors.sub,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Container(
                        height: 6 + 46 * (point.total / safeMax),
                        margin: const EdgeInsets.symmetric(horizontal: 5),
                        decoration: BoxDecoration(
                          color: point.month == _month
                              ? AppColors.green
                              : AppColors.greenSoft,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        monthShortCn(point.month),
                        style: TextStyle(
                          fontSize: 8.5,
                          color: point.month == _month
                              ? AppColors.ink
                              : AppColors.sub,
                          fontWeight: point.month == _month
                              ? FontWeight.w700
                              : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _hint(String text) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Text(
      text,
      style: const TextStyle(fontSize: 9, color: Color(0xFFA19D96)),
    );
  }
}

class _PaymentLine {
  const _PaymentLine({
    required this.date,
    required this.accountName,
    required this.kind,
    required this.isRecharge,
    required this.amount,
  });

  final DateTime date;
  final String accountName;
  final UtilityKind kind;
  final bool isRecharge;
  final double amount;
}
