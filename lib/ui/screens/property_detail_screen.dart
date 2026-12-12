import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import 'property_screen.dart';

/// 单套房产：账户与账单的集中管理。
class PropertyDetailScreen extends ConsumerStatefulWidget {
  const PropertyDetailScreen({super.key, required this.propertyId});

  final String propertyId;

  @override
  ConsumerState<PropertyDetailScreen> createState() =>
      _PropertyDetailScreenState();
}

class _PropertyDetailScreenState extends ConsumerState<PropertyDetailScreen> {
  @override
  Widget build(BuildContext context) {
    final ledger = ref.watch(ledgerProvider);
    final today = DateTime.now();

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
          data: (data) {
            PropertyRow? property;
            for (final item in data.properties) {
              if (item.id == widget.propertyId) property = item;
            }
            if (property == null) {
              return const EmptyPlaceholder(
                icon: Icons.apartment_rounded,
                title: '房产不存在',
                subtitle: '可能已经被删除。',
              );
            }
            return _content(data, property, today);
          },
        ),
      ),
    );
  }

  Widget _content(LedgerData data, PropertyRow property, DateTime today) {
    final accounts = data.accounts
        .where((a) => a.propertyId == property.id)
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final bills = LedgerCalc.billsFor(data, property.id, today);
    final summary = LedgerCalc.monthlySummary(data, property.id, today);

    var balance = 0.0;
    for (final account in accounts) {
      if (account.settlementMode != 'prepaid') continue;
      balance += LedgerCalc.balanceInfo(data, account, today).balance;
    }
    final unpaid = bills
        .where((info) => info.canPay)
        .fold<double>(0, (sum, info) => sum + info.remaining);

    return Column(
      children: [
        _topBar(property),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 28),
            children: [
              AppCard(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: _metric('本月消耗', yuan(summary.total), AppColors.ink),
                    ),
                    Expanded(
                      child: _metric('预存余额', yuan(balance), AppColors.green2),
                    ),
                    Expanded(
                      child: _metric(
                        '待缴',
                        unpaid <= 0 ? '—' : yuan(unpaid),
                        unpaid > 0 ? AppColors.amber : AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
              SectionHeader(
                title: '账户',
                trailing: GestureDetector(
                  onTap: _openCreateAccount,
                  child: const Text(
                    '+ 新建账户',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: AppColors.green2,
                    ),
                  ),
                ),
              ),
              if (accounts.isEmpty)
                const AppCard(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                  child: Text(
                    '还没有账户。先新建一块电表或一张物业费账户。',
                    style: TextStyle(fontSize: 10.5, color: AppColors.sub),
                  ),
                )
              else
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (var i = 0; i < accounts.length; i++)
                        _accountRow(data, accounts[i], today,
                            last: i == accounts.length - 1),
                    ],
                  ),
                ),
              SectionHeader(
                title: '账单',
                trailing: GestureDetector(
                  onTap: () => _openPay(null),
                  child: const Text(
                    '去缴费 ›',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: AppColors.green2,
                    ),
                  ),
                ),
              ),
              if (bills.isEmpty)
                const AppCard(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                  child: Text(
                    '还没有账单。到「账单」页记一张物业费/暖气费。',
                    style: TextStyle(fontSize: 10.5, color: AppColors.sub),
                  ),
                )
              else
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (var i = 0; i < bills.length; i++)
                        _billRow(bills[i], last: i == bills.length - 1),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              const Text(
                '点账户可以改名称与预警阈值，也能直接看余额曲线；点账单可直接缴费。',
                style: TextStyle(
                  fontSize: 9,
                  color: Color(0xFFA19D96),
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 18),
              AppCard(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                onTap: () => _deleteProperty(data, property),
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
                        Icons.delete_outline_rounded,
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
                            '删除房产',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.ink,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            '连同名下账户与全部记录一起删除，不可撤销',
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
          ),
        ),
      ],
    );
  }

  Widget _topBar(PropertyRow property) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
            color: const Color(0xFF45423D),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  property.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (property.address?.isNotEmpty == true)
                  Text(
                    property.address!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 9, color: AppColors.sub),
                  ),
              ],
            ),
          ),
          TextButton(
            onPressed: _openEditProperty,
            child: const Text(
              '编辑',
              style: TextStyle(fontSize: 11, color: AppColors.sub),
            ),
          ),
        ],
      ),
    );
  }

  Widget _metric(String label, String value, Color color) {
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
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  Widget _accountRow(
    LedgerData data,
    AccountRow account,
    DateTime today, {
    required bool last,
  }) {
    final kind = utilityKindFromId(account.kind);
    final prepaid = account.settlementMode == 'prepaid';
    final info = LedgerCalc.balanceInfo(data, account, today);

    final String value;
    final Color valueColor;
    final String sub;
    if (prepaid) {
      value = info.hasData ? yuan(info.balance) : '未记录';
      valueColor = info.hasData ? AppColors.ink : AppColors.sub;
      sub = info.daysLeft == null
          ? '预存 · 可用天数待估算'
          : '预存 · 预计可用 ${info.daysLeft!.floor()} 天';
    } else {
      final remaining = data.bills
          .where((bill) => bill.accountId == account.id)
          .fold<double>(0, (sum, bill) => sum + LedgerCalc.billRemaining(data, bill));
      value = remaining > 0.5 ? yuan(remaining) : '无待缴';
      valueColor = remaining > 0.5 ? AppColors.amber : AppColors.sub;
      sub = '出账 · 按账期缴费';
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openAccount(account),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: AppColors.lineSoft)),
        ),
        child: Row(
          children: [
            UtilityIcon(kind: kind, size: 28, iconSize: 15),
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
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 9, color: AppColors.sub),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              value,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: valueColor,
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

  Widget _billRow(BillInfo info, {required bool last}) {
    final color = switch (info.status) {
      BillStatus.paid => AppColors.green2,
      BillStatus.partial => AppColors.blue,
      BillStatus.unpaid => AppColors.amber,
      BillStatus.overdue => AppColors.red,
    };
    final background = switch (info.status) {
      BillStatus.paid => AppColors.greenSoft,
      BillStatus.partial => AppColors.blueSoft,
      BillStatus.unpaid => AppColors.amberSoft,
      BillStatus.overdue => AppColors.redSoft,
    };

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: info.canPay ? () => _openPay(info.bill.id) : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: AppColors.lineSoft)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    info.bill.title,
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
                    '${mmdd(info.bill.periodStart)}–${mmdd(info.bill.periodEnd)}'
                    ' · 截止 ${mmdd(info.bill.dueDate)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 9, color: AppColors.sub),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Text(
              info.canPay ? yuan(info.remaining) : '已缴清',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: info.canPay ? AppColors.ink : AppColors.sub,
              ),
            ),
            const SizedBox(width: 6),
            StatusTag(
              text: info.status.label,
              color: color,
              background: background,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openEditProperty() async {
    final data = ref.read(ledgerProvider).asData?.value;
    if (data == null) return;
    PropertyRow? property;
    for (final item in data.properties) {
      if (item.id == widget.propertyId) property = item;
    }
    if (property == null) return;
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => PropertyFormSheet(property: property),
    );
    if (changed == true) ref.invalidate(ledgerProvider);
  }

  Future<void> _deleteProperty(LedgerData data, PropertyRow property) async {
    final accountIds = {
      for (final account in data.accounts)
        if (account.propertyId == property.id) account.id,
    };
    final accountCount = accountIds.length;
    final recordCount =
        data.snapshots.where((r) => accountIds.contains(r.accountId)).length +
            data.payments.where((r) => accountIds.contains(r.accountId)).length +
            data.bills.where((r) => accountIds.contains(r.accountId)).length +
            data.readings
                .where(
                  (r) =>
                      accountIds.contains(r.accountId) ||
                      r.propertyId == property.id,
                )
                .length;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.card,
        title: const Text('删除房产？', style: TextStyle(fontSize: 15)),
        content: Text(
          '将删除「${property.name}」以及名下 $accountCount 个账户、'
          '$recordCount 条记录。\n\n'
          '如果已经开启云同步，删除后请再点一次「立即同步」，'
          '其他设备才会一起删除。此操作不可撤销。',
          style: const TextStyle(fontSize: 11.5, height: 1.7, color: AppColors.sub),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              '删除',
              style: TextStyle(
                color: AppColors.red,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await ref.read(databaseProvider).deleteProperty(property.id);
    if (!mounted) return;
    ref.invalidate(ledgerProvider);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    navigator.pop();
    messenger.showSnackBar(const SnackBar(content: Text('房产已删除')));
  }

  Future<void> _openCreateAccount() async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _CreateAccountSheet(propertyId: widget.propertyId),
    );
    if (changed == true) ref.invalidate(ledgerProvider);
  }

  Future<void> _openAccount(AccountRow account) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _AccountSheet(
        account: account,
        propertyId: widget.propertyId,
      ),
    );
    if (changed == true) ref.invalidate(ledgerProvider);
  }

  void _openPay(int? billId) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BillScreen(
          initialPropertyId: widget.propertyId,
          initialTab: 1,
          initialBillId: billId,
        ),
      ),
    );
  }
}

/// 新建账户：电/水/燃气默认预存，物业/暖气默认出账。
class _CreateAccountSheet extends ConsumerStatefulWidget {
  const _CreateAccountSheet({required this.propertyId});

  final String propertyId;

  @override
  ConsumerState<_CreateAccountSheet> createState() =>
      _CreateAccountSheetState();
}

class _CreateAccountSheetState extends ConsumerState<_CreateAccountSheet> {
  static const _kinds = [
    UtilityKind.electric,
    UtilityKind.water,
    UtilityKind.gas,
    UtilityKind.property,
    UtilityKind.heat,
  ];

  UtilityKind _kind = UtilityKind.electric;
  late final TextEditingController _name =
      TextEditingController(text: _defaultName(UtilityKind.electric));
  late final TextEditingController _threshold = TextEditingController(text: '50');
  bool _saving = false;

  static String _defaultName(UtilityKind kind) {
    return switch (kind) {
      UtilityKind.electric => '电表',
      UtilityKind.water => '水表',
      UtilityKind.gas => '燃气表',
      UtilityKind.property => '物业费',
      UtilityKind.heat => '暖气费',
    };
  }

  static bool _isPrepaid(UtilityKind kind) =>
      kind == UtilityKind.electric ||
      kind == UtilityKind.water ||
      kind == UtilityKind.gas;

  @override
  void dispose() {
    _name.dispose();
    _threshold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final prepaid = _isPrepaid(_kind);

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
          const Text(
            '新建账户',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final kind in _kinds)
                GestureDetector(
                  onTap: () => setState(() {
                    _kind = kind;
                    _name.text = _defaultName(kind);
                  }),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: _kind == kind ? kind.softColor : AppColors.card,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: _kind == kind ? kind.color : AppColors.line,
                      ),
                    ),
                    child: Text(
                      kind.feeLabel,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: _kind == kind ? kind.color : AppColors.sub,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          _row(
            '名称',
            TextField(
              controller: _name,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          _row(
            '结算方式',
            Text(
              prepaid ? '预存（先充钱再用）' : '出账（先出账再缴）',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Color(0xFF2C2A27),
              ),
            ),
          ),
          if (prepaid)
            _row(
              '预警阈值',
              TextField(
                controller: _threshold,
                textAlign: TextAlign.right,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style:
                    const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: '低于此值提醒',
                  hintStyle: TextStyle(fontSize: 11, color: Color(0xFFB7B2AA)),
                ),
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
                _saving ? '保存中…' : '新建',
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

  Widget _row(String label, Widget value) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.lineSoft)),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11.5, color: Color(0xFF6D6A64)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Align(alignment: Alignment.centerRight, child: value),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请填写账户名称')));
      return;
    }

    setState(() => _saving = true);
    try {
      await ref.read(databaseProvider).addAccount(
            propertyId: widget.propertyId,
            kind: _kind.name,
            name: name,
            settlementMode: _isPrepaid(_kind) ? 'prepaid' : 'billed',
            lowBalanceThreshold: _isPrepaid(_kind)
                ? double.tryParse(_threshold.text.trim())
                : null,
            sortOrder: _kinds.indexOf(_kind) + 1,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('新建失败：$error')));
      setState(() => _saving = false);
    }
  }
}

/// 账户设置：改名、改预警阈值，并直达余额曲线 / 缴费。
class _AccountSheet extends ConsumerStatefulWidget {
  const _AccountSheet({required this.account, required this.propertyId});

  final AccountRow account;
  final String propertyId;

  @override
  ConsumerState<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends ConsumerState<_AccountSheet> {
  late final TextEditingController _name =
      TextEditingController(text: widget.account.name);
  late final TextEditingController _threshold = TextEditingController(
    text: widget.account.lowBalanceThreshold?.toStringAsFixed(0) ?? '',
  );
  bool _saving = false;

  bool get _prepaid => widget.account.settlementMode == 'prepaid';

  @override
  void dispose() {
    _name.dispose();
    _threshold.dispose();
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
          Row(
            children: [
              UtilityIcon(
                kind: utilityKindFromId(widget.account.kind),
                size: 28,
                iconSize: 15,
              ),
              const SizedBox(width: 9),
              Text(
                _prepaid ? '编辑预存账户' : '编辑出账账户',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _row(
            '名称',
            TextField(
              controller: _name,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          if (_prepaid)
            _row(
              '预警阈值',
              TextField(
                controller: _threshold,
                textAlign: TextAlign.right,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style:
                    const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: '低于此值提醒',
                  hintStyle: TextStyle(fontSize: 11, color: Color(0xFFB7B2AA)),
                ),
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    onPressed: _openTarget,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.green2,
                      side: const BorderSide(color: AppColors.line),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                    child: Text(
                      _prepaid ? '余额曲线' : '去缴账单',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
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
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Center(
            child: TextButton(
              onPressed: _saving ? null : _delete,
              child: const Text(
                '删除账户',
                style: TextStyle(fontSize: 11, color: AppColors.red),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, Widget value) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.lineSoft)),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11.5, color: Color(0xFF6D6A64)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Align(alignment: Alignment.centerRight, child: value),
          ),
        ],
      ),
    );
  }

  void _openTarget() {
    final navigator = Navigator.of(context);
    navigator.pop(false);
    if (_prepaid) {
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => BalanceCurveScreen(
            propertyId: widget.propertyId,
            initialKind: utilityKindFromId(widget.account.kind),
          ),
        ),
      );
    } else {
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => BillScreen(
            initialPropertyId: widget.propertyId,
            initialTab: 1,
          ),
        ),
      );
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请填写账户名称')));
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(databaseProvider).updateAccount(
            id: widget.account.id,
            name: name,
            lowBalanceThreshold: _prepaid
                ? double.tryParse(_threshold.text.trim())
                : widget.account.lowBalanceThreshold,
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

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.card,
        title: const Text('删除账户？', style: TextStyle(fontSize: 15)),
        content: const Text(
          '该账户的余额、充值、账单与抄表记录会一起删除。\n\n'
          '如果已经开启云同步，删除后请再点一次「立即同步」，'
          '其他设备才会一起删除。此操作不可撤销。',
          style: TextStyle(fontSize: 11.5, height: 1.7),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              '删除',
              style: TextStyle(
                color: AppColors.red,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      await ref.read(databaseProvider).deleteAccount(widget.account.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('删除失败：$error')));
      setState(() => _saving = false);
    }
  }
}
