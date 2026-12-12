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
import 'balance_curve_screen.dart';
import 'bill_screen.dart';
import 'history_screen.dart';

class OverviewScreen extends ConsumerWidget {
  const OverviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ledger = ref.watch(ledgerProvider);
    final propertyId = ref.watch(propertyFilterProvider);
    final today = ref.watch(todayProvider);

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
          data: (data) => _Body(
            data: data,
            propertyId: propertyId,
            today: today,
          ),
        ),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({
    required this.data,
    required this.propertyId,
    required this.today,
  });

  final LedgerData data;
  final String? propertyId;
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = LedgerCalc.monthlySummary(data, propertyId, today);
    final balances = LedgerCalc.balancesByKind(data, propertyId, today);
    final reminders = LedgerCalc.reminders(data, propertyId, today);

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 110),
      children: [
        _Header(today: today),
        const SizedBox(height: 10),
        PropertyChips(
          properties: data.properties.where((p) => !p.archived).toList(),
          selected: propertyId,
          onSelect: (value) =>
              ref.read(propertyFilterProvider.notifier).select(value),
        ),
        const SizedBox(height: 12),
        _HeroCard(summary: summary),
        SectionHeader(title: '账户余额', trailing: _hint('轻点查看曲线')),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < balances.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: _BalanceCard(
                    data: data,
                    balance: balances[i],
                    propertyId: propertyId,
                  ),
                ),
              ],
            ],
          ),
        ),
        SectionHeader(title: '本月用量 · 估算', trailing: _hint('按单价折算')),
        _UsageCard(summary: summary),
        SectionHeader(
          title: '提醒',
          trailing: reminders.isEmpty
              ? null
              : _hint('${reminders.length} 条'),
        ),
        if (reminders.isEmpty)
          const AppCard(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            child: Text(
              '暂无提醒，余额和账单都还正常。',
              style: TextStyle(fontSize: 11, color: AppColors.sub),
            ),
          )
        else
          for (final reminder in reminders) ...[
            _ReminderCard(
              reminder: reminder,
              onTap: reminder.billId == null
                  ? null
                  : () => _openBill(context, reminder.billId!),
            ),
            const SizedBox(height: 7),
          ],
        SectionHeader(title: '记录', trailing: _hint('可修改、可删除')),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const HistoryScreen()),
          ),
          child: Row(
            children: [
              Container(
                width: 27,
                height: 27,
                decoration: BoxDecoration(
                  color: AppColors.greenSoft,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.receipt_long_rounded,
                  size: 15,
                  color: AppColors.green2,
                ),
              ),
              const SizedBox(width: 9),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '记录历史',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      '充值、缴费、账单、余额都能改',
                      style: TextStyle(fontSize: 9, color: AppColors.sub),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: Color(0xFFC9C4BA),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _hint(String text) => Text(
        text,
        style: const TextStyle(
          fontSize: 10.5,
          color: AppColors.sub,
          fontWeight: FontWeight.w400,
        ),
      );

  /// 点提醒里的账单，直接进入缴费，并定位到账单所属房产。
  void _openBill(BuildContext context, int billId) {
    String? targetProperty = propertyId;
    if (targetProperty == null) {
      for (final bill in data.bills) {
        if (bill.id != billId) continue;
        for (final account in data.accounts) {
          if (account.id == bill.accountId) {
            targetProperty = account.propertyId;
            break;
          }
        }
        break;
      }
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BillScreen(
          initialPropertyId: targetProperty,
          initialTab: 1,
          initialBillId: billId,
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.today});

  final DateTime today;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${today.month}月${today.day}日 ${weekdayCn(today)}',
                  style: const TextStyle(fontSize: 11, color: AppColors.sub),
                ),
                const SizedBox(height: 3),
                const Text(
                  '我的家',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                    height: 1.15,
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
              color: AppColors.greenSoft,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: const Text(
              '家',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.green,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.summary});

  final MonthlySummary summary;

  static const _order = [
    UtilityKind.property,
    UtilityKind.heat,
    UtilityKind.electric,
    UtilityKind.gas,
    UtilityKind.water,
  ];

  @override
  Widget build(BuildContext context) {
    final total = summary.total;
    final parts = _order
        .where((kind) => (summary.byKind[kind] ?? 0) > 0.5)
        .map((kind) => MapEntry(kind, summary.byKind[kind]!))
        .toList();

    final intPart = total.floor();
    final cents = ((total - intPart) * 100).round().clamp(0, 99);

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.greenDark, AppColors.greenMid, AppColors.green2],
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: AppColors.green.withValues(alpha: 0.22),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Stack(
          children: [
            Positioned(
              right: -44,
              top: -54,
              child: Container(
                width: 156,
                height: 156,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '本月居住支出',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.white.withValues(alpha: 0.75),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: const Text(
                          '消耗费用',
                          style: TextStyle(fontSize: 9, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '¥${NumberFormat('#,##0').format(intPart)}',
                          style: const TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1,
                            color: Colors.white,
                          ),
                        ),
                        TextSpan(
                          text: '.${cents.toString().padLeft(2, '0')}',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 3),
                  _DeltaLine(summary: summary),
                  const SizedBox(height: 12),
                  _StackBar(parts: parts, total: total),
                  const SizedBox(height: 8),
                  _CompositionLegend(parts: parts, total: total),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeltaLine extends StatelessWidget {
  const _DeltaLine({required this.summary});

  final MonthlySummary summary;

  @override
  Widget build(BuildContext context) {
    final delta = summary.dailyDeltaPercent;
    final hasPrevious = summary.previousDailyAverage > 0;

    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '日均 ${yuan(summary.dailyAverage)}',
            style: TextStyle(
              fontSize: 10.5,
              color: Colors.white.withValues(alpha: 0.72),
            ),
          ),
          if (hasPrevious)
            TextSpan(
              text: ' · 上月日均 ${yuan(summary.previousDailyAverage)}',
              style: TextStyle(
                fontSize: 10.5,
                color: Colors.white.withValues(alpha: 0.72),
              ),
            ),
          if (delta != null)
            TextSpan(
              text:
                  '（${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(1)}%）',
              style: const TextStyle(
                fontSize: 10.5,
                color: Color(0xFFC9EFD9),
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }
}

class _StackBar extends StatelessWidget {
  const _StackBar({required this.parts, required this.total});

  final List<MapEntry<UtilityKind, double>> parts;
  final double total;

  @override
  Widget build(BuildContext context) {
    if (total <= 0 || parts.isEmpty) {
      return Container(
        height: 7,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(99),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: SizedBox(
        height: 7,
        child: Row(
          children: [
            for (final part in parts)
              Expanded(
                flex: (part.value / total * 1000).round().clamp(1, 1000),
                child: Container(color: part.key.color),
              ),
          ],
        ),
      ),
    );
  }
}

class _CompositionLegend extends StatelessWidget {
  const _CompositionLegend({required this.parts, required this.total});

  final List<MapEntry<UtilityKind, double>> parts;
  final double total;

  @override
  Widget build(BuildContext context) {
    if (total <= 0) {
      return Text(
        '本月还没有可归集的消耗。',
        style: TextStyle(
          fontSize: 9,
          color: Colors.white.withValues(alpha: 0.72),
        ),
      );
    }

    return Wrap(
      spacing: 10,
      runSpacing: 5,
      children: [
        for (final part in parts)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  color: part.key.color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '${part.key.label} ${(part.value / total * 100).round()}%',
                style: TextStyle(
                  fontSize: 9,
                  color: Colors.white.withValues(alpha: 0.72),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({
    required this.data,
    required this.balance,
    required this.propertyId,
  });

  final LedgerData data;
  final KindBalance balance;
  final String? propertyId;

  @override
  Widget build(BuildContext context) {
    final days = balance.daysLeft;
    var dayColor = AppColors.sub;
    String dayText;
    if (balance.accountIds.isEmpty) {
      dayText = '未配置';
    } else if (days == null) {
      dayText = '暂无消耗数据';
    } else {
      final value = days.floor();
      dayText = '预计可用 $value 天';
      if (value <= 3) {
        dayColor = AppColors.red;
      } else if (value <= 10) {
        dayColor = AppColors.amber;
      }
    }

    return AppCard(
      padding: const EdgeInsets.all(9),
      onTap: () => _openCurve(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UtilityIcon(kind: balance.kind),
          const SizedBox(height: 5),
          Text(
            yuan(balance.balance),
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            '${balance.kind.feeLabel}余额',
            style: const TextStyle(fontSize: 9.5, color: AppColors.sub),
          ),
          const SizedBox(height: 3),
          Text(
            dayText,
            style: TextStyle(
              fontSize: 9.5,
              color: dayColor,
              fontWeight: dayColor == AppColors.sub
                  ? FontWeight.w400
                  : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  void _openCurve(BuildContext context) {
    String? curvePropertyId = propertyId;

    for (final account in data.accounts) {
      if (account.kind != balance.kind.name) continue;
      if (account.settlementMode != 'prepaid') continue;
      if (propertyId != null && account.propertyId != propertyId) continue;
      curvePropertyId ??= account.propertyId;
      break;
    }

    // 没有账户或余额数据时也进入曲线页，由曲线页展示明确的空状态。
    if (curvePropertyId == null) {
      for (final property in data.properties) {
        if (property.archived) continue;
        curvePropertyId = property.id;
        break;
      }
    }
    if (curvePropertyId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('还没有房产，请先在「房产」里添加。')),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BalanceCurveScreen(
          propertyId: curvePropertyId!,
          initialKind: balance.kind,
        ),
      ),
    );
  }
}

class _UsageCard extends StatelessWidget {
  const _UsageCard({required this.summary});

  final MonthlySummary summary;

  static const _kinds = [
    UtilityKind.electric,
    UtilityKind.water,
    UtilityKind.gas,
  ];

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Column(
        children: [
          for (var i = 0; i < _kinds.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: AppColors.lineSoft),
            _row(_kinds[i]),
          ],
        ],
      ),
    );
  }

  Widget _row(UtilityKind kind) {
    final cost = summary.byKind[kind] ?? 0;
    final quantity = kind.tariff > 0 ? cost / kind.tariff : 0;

    final currentDaily = summary.elapsedDays > 0
        ? cost / summary.elapsedDays
        : 0.0;
    final previousDaily = summary.previousDays > 0
        ? (summary.previousByKind[kind] ?? 0) / summary.previousDays
        : 0.0;
    final delta = previousDaily > 0
        ? (currentDaily - previousDaily) / previousDaily * 100
        : null;

    final quantityText = kind == UtilityKind.electric
        ? NumberFormat('0').format(quantity)
        : NumberFormat('0.0').format(quantity);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          UtilityDot(kind: kind),
          const SizedBox(width: 9),
          SizedBox(
            width: 32,
            child: Text(
              kind.label,
              style: const TextStyle(fontSize: 12, color: Color(0xFF45423D)),
            ),
          ),
          const Spacer(),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: quantityText,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                TextSpan(
                  text: ' ${kind.unit}',
                  style: const TextStyle(
                    fontSize: 9.5,
                    color: AppColors.sub,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 50,
            child: Text(
              delta == null
                  ? '—'
                  : '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(1)}%',
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 10,
                color: delta == null
                    ? AppColors.sub
                    : delta <= 0
                        ? AppColors.green2
                        : AppColors.red,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReminderCard extends StatelessWidget {
  const _ReminderCard({required this.reminder, this.onTap});

  final ReminderItem reminder;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (tag, color, background) = switch (reminder.severity) {
      ReminderSeverity.warning => ('预警', AppColors.amber, AppColors.amberSoft),
      ReminderSeverity.due => ('待缴', AppColors.amber, AppColors.amberSoft),
      ReminderSeverity.overdue => ('逾期', AppColors.red, AppColors.redSoft),
    };

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      radius: 15,
      onTap: onTap,
      child: Row(
        children: [
          UtilityIcon(kind: reminder.kind),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  reminder.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  reminder.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 9.5,
                    color: AppColors.sub,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          StatusTag(text: tag, color: color, background: background),
        ],
      ),
    );
  }
}
