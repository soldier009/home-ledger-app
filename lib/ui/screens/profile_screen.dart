import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/providers.dart';
import '../../domain/calc.dart';
import '../../domain/export.dart';
import '../../domain/models.dart';
import '../../domain/money.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// 我的：预警阈值集中管理、数据导出与关于信息。
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ledger = ref.watch(ledgerProvider);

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
          data: (data) => _body(context, ref, data),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, LedgerData data) {
    final today = DateTime.now();
    final summary = LedgerCalc.monthlySummary(data, null, today);
    final unpaid = data.bills.fold<double>(
      0,
      (sum, bill) => sum + LedgerCalc.billRemaining(data, bill),
    );

    final prepaid = data.accounts
        .where((account) => account.settlementMode == 'prepaid')
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final propertiesById = {for (final item in data.properties) item.id: item};

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 110),
      children: [
        const Text(
          '我的',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          '提醒规则、数据导出都在这里。数据只保存在这台设备上。',
          style: TextStyle(fontSize: 9.5, color: AppColors.sub, height: 1.55),
        ),
        const SizedBox(height: 12),
        AppCard(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            children: [
              Expanded(
                child: _metric('房产', '${data.properties.length}', '套'),
              ),
              Expanded(
                child: _metric('账户', '${data.accounts.length}', '个'),
              ),
              Expanded(
                child: _metric('本月消耗', yuan(summary.total), ''),
              ),
              Expanded(
                child: _metric(
                  '待缴',
                  unpaid <= 0 ? '—' : yuan(unpaid),
                  '',
                ),
              ),
            ],
          ),
        ),
        SectionHeader(
          title: '预警阈值',
          trailing: const Text(
            '点账户修改',
            style: TextStyle(fontSize: 9, color: Color(0xFFA19D96)),
          ),
        ),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < prepaid.length; i++)
                _thresholdRow(
                  context,
                  ref,
                  prepaid[i],
                  propertiesById[prepaid[i].propertyId]?.name ?? '未命名房产',
                  last: i == prepaid.length - 1,
                ),
              if (prepaid.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                  child: Text(
                    '还没有预存账户。',
                    style: TextStyle(fontSize: 10.5, color: AppColors.sub),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          '余额低于阈值，或按最近消耗推算「可用不足 10 天」时，总览会把该账户列为预警。',
          style: TextStyle(fontSize: 9, color: Color(0xFFA19D96), height: 1.6),
        ),
        SectionHeader(
          title: '数据',
          trailing: Text(
            '${data.snapshots.length} 条余额 · ${data.payments.length} 笔付款',
            style: const TextStyle(fontSize: 9, color: Color(0xFFA19D96)),
          ),
        ),
        AppCard(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          onTap: () => _export(context, data),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: AppColors.greenSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.download_rounded,
                  size: 16,
                  color: AppColors.green2,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '导出全部数据',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      '生成 JSON 并复制到剪贴板，可粘贴到备忘录或网盘保存',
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
        const SizedBox(height: 7),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              const Icon(
                Icons.lock_outline_rounded,
                size: 15,
                color: AppColors.sub,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '本地优先：数据存在设备 SQLite 中，不上传任何服务器。',
                  style: const TextStyle(fontSize: 9.5, color: AppColors.sub, height: 1.5),
                ),
              ),
            ],
          ),
        ),
        SectionHeader(title: '关于'),
        AppCard(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    '家账',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '版本 1.0.0',
                    style: const TextStyle(fontSize: 9.5, color: AppColors.sub),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                '记录多套房的水电燃气余额与物业、暖气账单；余额靠定期打点推算，'
                '账单支持分次缴纳。记账口径分「消耗（按账期）」与「实付（按付款日期）」。',
                style: TextStyle(fontSize: 9.5, color: AppColors.sub, height: 1.65),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _metric(String label, String value, String unit) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 9, color: AppColors.sub)),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: AppColors.ink,
                ),
              ),
              if (unit.isNotEmpty)
                Text(
                  ' $unit',
                  style: const TextStyle(fontSize: 8.5, color: AppColors.sub),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _thresholdRow(
    BuildContext context,
    WidgetRef ref,
    AccountRow account,
    String propertyName, {
    required bool last,
  }) {
    final kind = utilityKindFromId(account.kind);
    final threshold = account.lowBalanceThreshold;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () async {
        final changed = await showModalBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          backgroundColor: AppColors.card,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          builder: (_) => _ThresholdSheet(
            account: account,
            propertyName: propertyName,
          ),
        );
        if (changed == true) ref.invalidate(ledgerProvider);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: AppColors.lineSoft)),
        ),
        child: Row(
          children: [
            UtilityIcon(kind: kind, size: 26, iconSize: 14),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    account.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    propertyName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 9, color: AppColors.sub),
                  ),
                ],
              ),
            ),
            Text(
              threshold == null ? '未设置' : yuanZero(threshold),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: threshold == null ? AppColors.sub : AppColors.ink,
              ),
            ),
            const SizedBox(width: 2),
            const Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: Color(0xFFC9C4BA),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _export(BuildContext context, LedgerData data) async {
    final json = LedgerExport.toJson(data);
    await Clipboard.setData(ClipboardData(text: json));
    if (!context.mounted) return;
    final kilobytes = (json.length / 1024).toStringAsFixed(1);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已复制 $kilobytes KB 数据到剪贴板')),
    );
  }
}

class _ThresholdSheet extends ConsumerStatefulWidget {
  const _ThresholdSheet({required this.account, required this.propertyName});

  final AccountRow account;
  final String propertyName;

  @override
  ConsumerState<_ThresholdSheet> createState() => _ThresholdSheetState();
}

class _ThresholdSheetState extends ConsumerState<_ThresholdSheet> {
  late final TextEditingController _value = TextEditingController(
    text: widget.account.lowBalanceThreshold?.toStringAsFixed(0) ?? '',
  );
  bool _saving = false;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 10, 18, 18 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 34,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFE2DED7),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '${widget.propertyName} · ${widget.account.name}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            '余额低于这个数时提醒；留空表示不按余额预警。',
            style: TextStyle(fontSize: 9.5, color: AppColors.sub, height: 1.55),
          ),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.lineSoft)),
            ),
            child: Row(
              children: [
                const Text(
                  '预警阈值',
                  style: TextStyle(fontSize: 11.5, color: Color(0xFF6D6A64)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _value,
                          textAlign: TextAlign.right,
                          keyboardType:
                              const TextInputType.numberWithOptions(decimal: true),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                          decoration: const InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            contentPadding: EdgeInsets.zero,
                            hintText: '不设置',
                            hintStyle: TextStyle(
                              fontSize: 11,
                              color: Color(0xFFB7B2AA),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Text(
                        '元',
                        style: TextStyle(fontSize: 10.5, color: AppColors.sub),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.green,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              child: Text(
                _saving ? '保存中…' : '保存',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(databaseProvider).updateAccount(
            id: widget.account.id,
            name: widget.account.name,
            lowBalanceThreshold: double.tryParse(_value.text.trim()),
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('保存失败：$error')));
      setState(() => _saving = false);
    }
  }
}
