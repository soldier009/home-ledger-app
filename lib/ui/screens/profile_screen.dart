import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/providers.dart';
import '../../data/sync.dart';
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
          '提醒规则、数据导出与云端同步都在这里。数据默认只存在本机。',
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
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          onTap: () => _clearRecords(context, ref, data),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: AppColors.redSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.delete_sweep_rounded,
                  size: 16,
                  color: AppColors.red,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '清空记账数据',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      '删除全部余额、充值、账单与抄表记录，房产和账户保留',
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
                  '本地优先：数据默认存在设备 SQLite 中，只有同步时才会上传到自己的网盘。',
                  style: const TextStyle(
                    fontSize: 9.5,
                    color: AppColors.sub,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
        const _CloudBackupSection(),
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

  Future<void> _clearRecords(
    BuildContext context,
    WidgetRef ref,
    LedgerData data,
  ) async {
    final total = data.snapshots.length +
        data.payments.length +
        data.bills.length +
        data.readings.length;
    if (total == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('现在没有可清空的记录')),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          '清空记账数据？',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        content: Text(
          '将删除 $total 条余额、充值、账单与抄表记录，房产和账户保持不变。\n\n'
          '如果已经开启云同步，清空后请再点一次「立即同步」，'
          '其他设备才会一起清空。此操作不可撤销。',
          style: const TextStyle(fontSize: 11, height: 1.7, color: AppColors.sub),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              '确认清空',
              style: TextStyle(
                color: AppColors.red,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      final removed = await ref.read(databaseProvider).clearLedgerRecords();
      ref.invalidate(ledgerProvider);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已清空 $removed 条记录')),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('清空失败：$error')),
      );
    }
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

/// 云备份与同步：WebDAV 配置、立即同步、从云端覆盖恢复。
class _CloudBackupSection extends ConsumerStatefulWidget {
  const _CloudBackupSection();

  @override
  ConsumerState<_CloudBackupSection> createState() =>
      _CloudBackupSectionState();
}

class _CloudBackupSectionState extends ConsumerState<_CloudBackupSection> {
  final SyncConfigStore _store = SyncConfigStore();
  SyncConfig? _config;
  DateTime? _lastSync;
  bool _busy = false;
  String? _busyStep;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final config = await _store.load();
    final last = await _store.lastSyncAt();
    if (!mounted) return;
    setState(() {
      _config = config;
      _lastSync = last;
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    final configured = config?.isConfigured ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: '云备份与同步',
          trailing: Text(
            _lastSync == null ? '未同步' : '上次 ${_time(_lastSync!)}',
            style: const TextStyle(fontSize: 9, color: Color(0xFFA19D96)),
          ),
        ),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _tile(
                icon: Icons.cloud_outlined,
                title: configured
                    ? (kIsWeb ? '修改网页同步配置' : '修改 WebDAV 配置')
                    : (kIsWeb ? '配置网页同步' : '配置 WebDAV'),
                subtitle: configured
                    ? '${config!.host} · ${config.folder}'
                    : (kIsWeb ? '填写 Worker 地址和访问令牌' : '还没有配置网盘'),
                onTap: _editConfig,
              ),
              _tile(
                icon: Icons.sync_rounded,
                title: '立即同步',
                subtitle: _busy
                    ? (_busyStep ?? '正在同步…')
                    : (configured ? '合并本机与云端的记录' : '先配置网盘再同步'),
                onTap: _sync,
              ),
              _tile(
                icon: Icons.cloud_download_rounded,
                title: '从云端恢复',
                subtitle: '用云端数据覆盖本机，换机时使用',
                onTap: _restore,
                last: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          kIsWeb
              ? '网页版通过你自己的 Cloudflare Worker 中转；备份内容仍会加密，Worker 只看到密文。'
              : '坚果云示例：服务器 https://dav.jianguoyun.com/dav/ ，密码填坚果云 App「设置 → 第三方应用管理」生成的应用密码。',
          style: const TextStyle(
            fontSize: 9,
            color: Color(0xFFA19D96),
            height: 1.6,
          ),
        ),
      ],
    );
  }

  String _time(DateTime value) {
    String two(int input) => input.toString().padLeft(2, '0');
    return '${two(value.month)}-${two(value.day)} '
        '${two(value.hour)}:${two(value.minute)}';
  }

  Widget _tile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool last = false,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _busy ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: AppColors.lineSoft)),
        ),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: AppColors.greenSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 16, color: AppColors.green2),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 9, color: AppColors.sub),
                  ),
                ],
              ),
            ),
            if (_busy)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.green,
                ),
              )
            else
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: Color(0xFFC9C4BA),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _editConfig() async {
    final saved = await showModalBottomSheet<SyncConfig>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _SyncConfigSheet(
        initial: _config ?? const SyncConfig.empty(),
      ),
    );
    if (saved == null) return;
    await _store.save(saved);
    final config = await _store.load();
    if (!mounted) return;
    setState(() => _config = config);
    _toast('网盘配置已保存');
  }

  Future<void> _sync() async {
    final config = _config;
    if (config == null || !config.isConfigured) {
      await _editConfig();
      return;
    }
    setState(() {
      _busy = true;
      _busyStep = '正在读取云端…';
    });
    try {
      final result = await SyncService(db: ref.read(databaseProvider)).sync(
        onStep: (step) {
          if (mounted) setState(() => _busyStep = step);
        },
      );
      final last = await _store.lastSyncAt();
      if (!mounted) return;
      setState(() => _lastSync = last);
      ref.invalidate(ledgerProvider);
      _toast(
        result.conflicts > 0
            ? '同步完成：合并 ${result.applied} 条，冲突 ${result.conflicts} 条已保留副本'
            : '同步完成：合并 ${result.applied} 条',
      );
    } catch (error) {
      if (!mounted) return;
      _toast('同步失败：$error');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyStep = null;
        });
      }
    }
  }

  Future<void> _restore() async {
    final config = _config;
    if (config == null || !config.isConfigured) {
      await _editConfig();
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.card,
        title: const Text('从云端恢复？', style: TextStyle(fontSize: 15)),
        content: const Text(
          '会用云端数据覆盖本机所有记录，本机尚未同步的修改会丢失。',
          style: TextStyle(fontSize: 11.5, height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              '覆盖本机',
              style: TextStyle(color: AppColors.green),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      final report = await SyncService(db: ref.read(databaseProvider)).restore();
      if (!mounted) return;
      ref.invalidate(ledgerProvider);
      _toast('已从云端恢复：${report.total} 条记录');
    } catch (error) {
      if (!mounted) return;
      _toast('恢复失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class _SyncConfigSheet extends StatefulWidget {
  const _SyncConfigSheet({required this.initial});

  final SyncConfig initial;

  @override
  State<_SyncConfigSheet> createState() => _SyncConfigSheetState();
}

class _SyncConfigSheetState extends State<_SyncConfigSheet> {
  late final TextEditingController _server =
      TextEditingController(text: widget.initial.server);
  late final TextEditingController _username =
      TextEditingController(text: widget.initial.username);
  late final TextEditingController _password =
      TextEditingController(text: widget.initial.password);
  late final TextEditingController _folder =
      TextEditingController(text: widget.initial.folder);
  late final TextEditingController _secret =
      TextEditingController(text: widget.initial.secret);
  late final TextEditingController _proxyUrl =
      TextEditingController(text: widget.initial.proxyUrl);
  late final TextEditingController _proxyToken =
      TextEditingController(text: widget.initial.proxyToken);

  @override
  void dispose() {
    _server.dispose();
    _username.dispose();
    _password.dispose();
    _folder.dispose();
    _secret.dispose();
    _proxyUrl.dispose();
    _proxyToken.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 10, 18, 18 + bottomInset),
      child: SingleChildScrollView(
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
              kIsWeb ? '网页同步配置' : 'WebDAV 配置',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              kIsWeb
                  ? 'Worker 地址和同步访问令牌来自你的 Cloudflare 配置，坚果云密码保存在 Worker 中。'
                  : '备份会加密后存进你自己的网盘，服务器只保存这一个文件。',
              style: const TextStyle(
                fontSize: 9.5,
                color: AppColors.sub,
                height: 1.55,
              ),
            ),
            const SizedBox(height: 12),
            if (kIsWeb) ...[
              _field('Worker 地址', _proxyUrl, 'https://xxx.workers.dev'),
              _field('同步访问令牌', _proxyToken, 'Worker 的 SYNC_TOKEN', obscure: true),
            ] else ...[
              _field('服务器地址', _server, 'https://dav.jianguoyun.com/dav/'),
              _field('账号', _username, '登录邮箱'),
              _field('应用密码', _password, '网盘生成的第三方应用密码', obscure: true),
            ],
            _field('备份目录', _folder, '家账'),
            _field('加密口令', _secret, '建议填写，留空则明文上传', obscure: true),
            const Text(
              '口令只用于加解密备份，忘记后无法恢复；多台设备请填同一个口令。',
              style: TextStyle(
                fontSize: 9,
                color: Color(0xFFA19D96),
                height: 1.6,
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: FilledButton(
                onPressed: _save,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.green,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                child: const Text(
                  '保存',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller,
    String hint, {
    bool obscure = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 9.5, color: AppColors.sub),
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.paper,
              borderRadius: BorderRadius.circular(10),
            ),
            child: TextField(
              controller: controller,
              obscureText: obscure,
              style: const TextStyle(fontSize: 11.5),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: hint,
                hintStyle: const TextStyle(
                  fontSize: 10.5,
                  color: Color(0xFFB7B2AA),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _save() {
    Navigator.of(context).pop(
      SyncConfig(
        server: _server.text,
        username: _username.text,
        password: _password.text,
        folder: _folder.text,
        secret: _secret.text,
        proxyUrl: _proxyUrl.text,
        proxyToken: _proxyToken.text,
      ),
    );
  }
}
