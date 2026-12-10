import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/providers.dart';
import '../../domain/calc.dart';
import '../../domain/models.dart';
import '../../domain/money.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'record_screen.dart';

class BalanceCurveScreen extends ConsumerStatefulWidget {
  const BalanceCurveScreen({
    super.key,
    required this.propertyId,
    required this.initialKind,
  });

  final String propertyId;
  final UtilityKind initialKind;

  @override
  ConsumerState<BalanceCurveScreen> createState() => _BalanceCurveScreenState();
}

class _BalanceCurveScreenState extends ConsumerState<BalanceCurveScreen> {
  late UtilityKind _kind = widget.initialKind;

  @override
  Widget build(BuildContext context) {
    final ledger = ref.watch(ledgerProvider);
    final today = ref.watch(todayProvider);

    return Scaffold(
      backgroundColor: AppColors.paper,
      body: SafeArea(
        child: ledger.when(
          loading: () => const Center(
            child: CircularProgressIndicator(color: AppColors.green),
          ),
          error: (error, _) => Center(
            child: Text(
              '数据加载失败\n$error',
              style: const TextStyle(fontSize: 12, color: AppColors.sub),
            ),
          ),
          data: (data) => _content(context, data, today),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, LedgerData data, DateTime today) {
    PropertyRow? property;
    for (final item in data.properties) {
      if (item.id == widget.propertyId) {
        property = item;
        break;
      }
    }

    AccountRow? account;
    for (final item in data.accounts) {
      if (item.propertyId == widget.propertyId &&
          item.kind == _kind.name &&
          item.settlementMode == 'prepaid') {
        account = item;
        break;
      }
    }

    return Column(
      children: [
        _TopBar(
          propertyName: property?.name ?? '',
          onRecord: account == null
              ? null
              : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => RecordScreen(
                        initialPropertyId: widget.propertyId,
                        initialKind: _kind,
                        initialAccountId: account!.id,
                      ),
                    ),
                  ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
            children: [
              _kindChips(data),
              const SizedBox(height: 12),
              if (account == null)
                Padding(
                  padding: const EdgeInsets.only(top: 60),
                  child: EmptyPlaceholder(
                    icon: _kind.icon,
                    title: '该房产还没有${_kind.feeLabel}账户',
                    subtitle: '添加账户后即可记录余额并查看曲线。',
                  ),
                )
              else ..._accountContent(data, account, today),
            ],
          ),
        ),
      ],
    );
  }

  Widget _kindChips(LedgerData data) {
    bool hasAccount(UtilityKind kind) => data.accounts.any((a) =>
        a.propertyId == widget.propertyId &&
        a.kind == kind.name &&
        a.settlementMode == 'prepaid');

    return Row(
      children: [
        for (final kind in const [
          UtilityKind.electric,
          UtilityKind.water,
          UtilityKind.gas,
        ]) ...[
          if (kind != UtilityKind.electric) const SizedBox(width: 7),
          GestureDetector(
            onTap: () => setState(() => _kind = kind),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: _kind == kind ? AppColors.green : AppColors.card,
                borderRadius: BorderRadius.circular(99),
                border: Border.all(
                  color: _kind == kind ? AppColors.green : AppColors.line,
                ),
              ),
              child: Text(
                '${kind.label}表',
                style: TextStyle(
                  fontSize: 11.5,
                  color: _kind == kind
                      ? Colors.white
                      : hasAccount(kind)
                          ? const Color(0xFF5F5C57)
                          : AppColors.sub,
                  fontWeight:
                      _kind == kind ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _accountContent(
    LedgerData data,
    AccountRow account,
    DateTime today,
  ) {
    final property = data.propertyOf(account);
    final snapshots = LedgerCalc.snapshotsFor(data, account.id);
    final intervals = LedgerCalc.intervalsFor(data, account.id, today);
    final last = snapshots.isEmpty ? null : snapshots.last;
    final averageInfo = LedgerCalc.balanceInfo(data, account, today);

    String subtitle;
    if (last == null) {
      subtitle = '还没有余额记录';
    } else if (snapshots.length < 2) {
      subtitle = '${mmdd(last.date)} 首次记录 · 再记一次即可形成区间';
    } else {
      final previous = snapshots[snapshots.length - 2];
      final interval = intervals.isEmpty ? null : intervals.last;
      subtitle = '${mmdd(last.date)} 记录 · 上次 ${mmdd(previous.date)} '
          '${yuan(previous.balance)} · 已用 ${yuan(interval?.deduction ?? 0)}';
    }

    return [
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${account.name} · ${property?.name ?? ''} · 预存',
              style: const TextStyle(fontSize: 9.5, color: AppColors.sub),
            ),
            const SizedBox(height: 2),
            Text(
              yuan(averageInfo.balance),
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.8,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 9.5, color: AppColors.sub),
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      if (snapshots.length >= 2)
        AppCard(
          padding: const EdgeInsets.fromLTRB(8, 12, 12, 8),
          child: Column(
            children: [
              SizedBox(
                height: 200,
                child: _BalanceChart(
                  snapshots: snapshots,
                  today: today,
                  dailyAverage: averageInfo.dailyAverage,
                  color: _kind.color,
                ),
              ),
              const SizedBox(height: 6),
              _chartLegend(),
            ],
          ),
        )
      else
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
          child: Text(
            snapshots.isEmpty
                ? '还没有${_kind.feeLabel}余额记录，点右上角「记一笔」添加第一条。'
                : '再记一次余额即可画出曲线，也可以补录历史余额。',
            style: const TextStyle(fontSize: 11, color: AppColors.sub),
          ),
        ),
      SectionHeader(title: '计费区间', trailing: _trailing('按余额反推')),
      AppCard(
        padding: EdgeInsets.zero,
        child: intervals.isEmpty
            ? const Padding(
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                child: Text(
                  '暂无区间，先去记一次余额。',
                  style: TextStyle(fontSize: 11, color: AppColors.sub),
                ),
              )
            : Column(
                children: [
                  const _IntervalRow.header(),
                  for (final interval in intervals.reversed)
                    _IntervalRow(interval: interval),
                ],
              ),
      ),
      const SizedBox(height: 12),
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 3),
        child: Text(
          '两条快照都在同一个月：标「当月完整」，整段费用全额计入该月；跨月无法判断归属，标「跨月分摊」并按天数折算；最后一段仍在本月则标「本月进行中」。',
          style: TextStyle(
            fontSize: 9,
            color: Color(0xFFA19D96),
            height: 1.6,
          ),
        ),
      ),
    ];
  }

  Widget _trailing(String text) => Text(
        text,
        style: const TextStyle(fontSize: 10.5, color: AppColors.sub),
      );

  Widget _chartLegend() {
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      children: [
        _legendItem(_kind.color, '已记录'),
        _legendItem(_kind.softColor, '进行中'),
        _legendItem(const Color(0xFFB7B2AA), '待记录'),
      ],
    );
  }

  Widget _legendItem(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 9, color: Color(0xFF6D6A64)),
        ),
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.propertyName, required this.onRecord});

  final String propertyName;
  final VoidCallback? onRecord;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 14, 6),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
            color: const Color(0xFF45423D),
          ),
          const Text(
            '余额曲线',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          if (propertyName.isNotEmpty) ...[
            const SizedBox(width: 6),
            Text(
              propertyName,
              style: const TextStyle(fontSize: 10, color: AppColors.sub),
            ),
          ],
          const Spacer(),
          if (onRecord != null)
            TextButton(
              onPressed: onRecord,
              child: const Text(
                '记一笔',
                style: TextStyle(fontSize: 11, color: AppColors.green2),
              ),
            ),
        ],
      ),
    );
  }
}

class _BalanceChart extends StatelessWidget {
  const _BalanceChart({
    required this.snapshots,
    required this.today,
    required this.dailyAverage,
    required this.color,
  });

  final List<SnapshotRow> snapshots;
  final DateTime today;
  final double dailyAverage;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final last = snapshots.last;
    final monthEnd = DateTime(today.year, today.month + 1, 0);
    final sameMonth = LedgerCalc.sameMonth(last.date, today);
    final showProjection = sameMonth && dailyAverage > 0;
    final daysToMonthEnd =
        LedgerCalc.daysBetween(LedgerCalc.dateOnly(last.date), monthEnd);
    final projected = showProjection
        ? math.max(0.0, last.balance - dailyAverage * daysToMonthEnd)
        : 0.0;

    final values = [
      for (final snapshot in snapshots) snapshot.balance,
      if (showProjection) projected,
    ];
    final maxValue = values.reduce(math.max);
    final axisMax = _axisMax(maxValue);

    final labels = <int, String>{
      0: mmdd(snapshots.first.date),
      snapshots.length - 1: mmdd(last.date),
      if (showProjection) snapshots.length: mmdd(monthEnd),
    };

    final recordedSpots = List<FlSpot>.generate(
      snapshots.length,
      (index) => FlSpot(index.toDouble(), snapshots[index].balance),
    );

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: math.max(1, snapshots.length - 1 + (showProjection ? 1 : 0))
            .toDouble(),
        minY: 0,
        maxY: axisMax,
        clipData: const FlClipData.all(),
        lineTouchData: const LineTouchData(enabled: false),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: axisMax / 2,
          getDrawingHorizontalLine: (value) => FlLine(
            color: value == 0 ? const Color(0xFFE3DDD2) : AppColors.line,
            strokeWidth: 1,
          ),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 32,
              interval: axisMax / 2,
              getTitlesWidget: (value, meta) => Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Text(
                  NumberFormat('0').format(value),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 8,
                    color: Color(0xFFA19D96),
                  ),
                ),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 22,
              interval: 1,
              getTitlesWidget: (value, meta) {
                final label = labels[value.round()];
                if (label == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 8,
                      color: Color(0xFFA19D96),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: recordedSpots,
            isCurved: false,
            color: color,
            barWidth: 2,
            isStrokeCapRound: true,
            isStrokeJoinRound: true,
            dotData: FlDotData(
              show: true,
              getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
                radius: 3,
                color: AppColors.card,
                strokeWidth: 2,
                strokeColor: color,
              ),
            ),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  color.withValues(alpha: 0.13),
                  color.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
          if (showProjection)
            LineChartBarData(
              spots: [
                FlSpot((snapshots.length - 1).toDouble(), last.balance),
                FlSpot(snapshots.length.toDouble(), projected),
              ],
              isCurved: false,
              color: color.withValues(alpha: 0.55),
              barWidth: 2,
              dashArray: [3, 3],
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(show: false),
            ),
        ],
      ),
    );
  }

  double _axisMax(double maxValue) {
    if (maxValue <= 0) return 10;
    if (maxValue < 40) return (maxValue / 10).ceil() * 10.0;
    if (maxValue < 200) return (maxValue / 20).ceil() * 20.0;
    return (maxValue / 50).ceil() * 50.0;
  }
}

class _IntervalRow extends StatelessWidget {
  const _IntervalRow({required this.interval}) : isHeader = false;

  const _IntervalRow.header()
      : interval = null,
        isHeader = true;

  final BalanceInterval? interval;
  final bool isHeader;

  @override
  Widget build(BuildContext context) {
    if (isHeader) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        color: const Color(0xFFFCFBF9),
        child: const Row(
          children: [
            Expanded(flex: 11, child: _HeaderText('区间')),
            Expanded(flex: 10, child: _HeaderText('扣费', alignRight: true)),
            Expanded(flex: 9, child: _HeaderText('状态', alignRight: true)),
          ],
        ),
      );
    }

    final item = interval!;
    final statusColor = switch (item.status) {
      IntervalStatus.real => AppColors.green2,
      IntervalStatus.estimated => AppColors.amber,
      IntervalStatus.ongoing => AppColors.blue,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.lineSoft)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 11,
            child: Text(
              '${mmdd(item.start)}–${mmdd(item.end)}',
              style: const TextStyle(fontSize: 10.5, color: Color(0xFF45423D)),
            ),
          ),
          Expanded(
            flex: 10,
            child: Text(
              yuan(item.deduction),
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: AppColors.ink,
              ),
            ),
          ),
          Expanded(
            flex: 9,
            child: Text(
              item.status.label,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 10,
                color: statusColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderText extends StatelessWidget {
  const _HeaderText(this.text, {this.alignRight = false});

  final String text;
  final bool alignRight;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textAlign: alignRight ? TextAlign.right : TextAlign.left,
      style: const TextStyle(fontSize: 9, color: AppColors.sub),
    );
  }
}
