import 'dart:math' as math;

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

/// 账单：物业费 / 暖气费等按周期出账的账户。
/// 两个动作：记账单（出账）、缴账单（缴费并分摊到某张账单）。
class BillScreen extends ConsumerStatefulWidget {
  const BillScreen({
    super.key,
    this.initialPropertyId,
    this.initialTab = 0,
    this.initialBillId,
  });

  final String? initialPropertyId;
  final int initialTab;
  final int? initialBillId;

  @override
  ConsumerState<BillScreen> createState() => _BillScreenState();
}

class _BillScreenState extends ConsumerState<BillScreen> {
  late int _tab = widget.initialTab;
  String? _propertyId;
  String? _accountId;
  int? _billId;

  DateTime _periodStart = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _periodEnd = DateTime(DateTime.now().year, DateTime.now().month + 1, 0);
  DateTime _dueDate = DateTime(DateTime.now().year, DateTime.now().month, 25);
  DateTime _payDate = DateTime.now();

  bool _saving = false;
  bool _silent = false;
  bool _payInitialized = false;
  String _autoTitle = '';

  final _titleController = TextEditingController();
  final _amountController = TextEditingController();
  final _payController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _propertyId = widget.initialPropertyId;
    _billId = widget.initialBillId;
    _titleController.addListener(_refresh);
    _amountController.addListener(_refresh);
    _payController.addListener(_refresh);
  }

  void _refresh() {
    if (_silent || !mounted) return;
    setState(() {});
  }

  /// 在 build 中回填默认值时使用，避免触发 setState。
  void _setTextSilently(TextEditingController controller, String text) {
    _silent = true;
    controller.text = text;
    _silent = false;
  }

  @override
  void dispose() {
    _titleController.removeListener(_refresh);
    _amountController.removeListener(_refresh);
    _payController.removeListener(_refresh);
    _titleController.dispose();
    _amountController.dispose();
    _payController.dispose();
    super.dispose();
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<DateTime?> _pickDate(DateTime initial, String helpText) {
    return showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      helpText: helpText,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ledger = ref.watch(ledgerProvider);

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
          data: _buildContent,
        ),
      ),
    );
  }

  Widget _buildContent(LedgerData data) {
    final properties =
        data.properties.where((property) => !property.archived).toList();
    if (properties.isEmpty) {
      return const EmptyPlaceholder(
        icon: Icons.apartment_rounded,
        title: '还没有房产',
        subtitle: '先在「房产」里添加一套房子。',
      );
    }

    PropertyRow property = properties.first;
    for (final item in properties) {
      if (item.id == _propertyId) {
        property = item;
        break;
      }
    }
    _propertyId = property.id;

    final bills = LedgerCalc.billsFor(data, property.id, DateTime.now());
    final unpaidTotal = bills
        .where((info) => info.canPay)
        .fold<double>(0, (sum, info) => sum + info.remaining);

    return Column(
      children: [
        _topBar(),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 28),
            children: [
              _segmented(),
              const SizedBox(height: 10),
              _propertyCard(properties, property),
              const SizedBox(height: 10),
              Text(
                _tab == 0
                    ? '物业费、暖气费这类按周期出账的账户，先记一张账单，再缴费。'
                    : '选择一张账单缴费，可一次缴清也可分次缴纳，金额会累加到账单。',
                style: const TextStyle(
                  fontSize: 9.5,
                  color: AppColors.sub,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 12),
              if (_tab == 0)
                ..._billForm(data, property)
              else
                ..._payForm(bills, unpaidTotal),
            ],
          ),
        ),
      ],
    );
  }

  Widget _topBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
            color: const Color(0xFF45423D),
          ),
          const Text(
            '账单',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text(
              '取消',
              style: TextStyle(fontSize: 11, color: AppColors.sub),
            ),
          ),
        ],
      ),
    );
  }

  Widget _segmented() {
    const labels = ['记账单', '缴账单'];
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFFEFEDE8),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: [
          for (var index = 0; index < labels.length; index++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _tab = index),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  decoration: BoxDecoration(
                    color: _tab == index ? AppColors.card : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: _tab == index
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.06),
                              blurRadius: 3,
                              offset: const Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    labels[index],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: _tab == index
                          ? AppColors.green
                          : const Color(0xFF6D6A64),
                      fontWeight: _tab == index
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- 记账单

  List<Widget> _billForm(
    LedgerData data,
    PropertyRow property,
  ) {
    final accounts = data.accounts
        .where((account) =>
            account.propertyId == property.id &&
            account.settlementMode == 'billed')
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    if (accounts.isEmpty) {
      return [_emptyAccounts(property)];
    }

    AccountRow account = accounts.first;
    for (final item in accounts) {
      if (item.id == _accountId) {
        account = item;
        break;
      }
    }
    _accountId = account.id;
    _syncAutoTitle(account);

    final amount = double.tryParse(_amountController.text.trim());
    final days = LedgerCalc.daysBetween(_periodStart, _periodEnd) + 1;

    return [
      AppCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            _formRow('账户', _accountDropdown(accounts, account)),
            const Divider(height: 1, color: AppColors.lineSoft),
            _formRow('账单名称', _textField(_titleController, '如：物业费 · 12月')),
            const Divider(height: 1, color: AppColors.lineSoft),
            _formRow(
              '账期',
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _fullDateText(_periodStart, () => _editPeriodStart()),
                    const Text(
                      ' ~ ',
                      style: TextStyle(fontSize: 10, color: AppColors.sub),
                    ),
                    _fullDateText(_periodEnd, () => _editPeriodEnd()),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, color: AppColors.lineSoft),
            _formRow('应缴金额', _moneyField(_amountController, '0.00')),
            const Divider(height: 1, color: AppColors.lineSoft),
            _formRow('缴费截止', _fullDateText(_dueDate, () => _editDueDate())),
          ],
        ),
      ),
      const SizedBox(height: 10),
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(
          children: [
            Expanded(
              child: Text(
                amount == null || days <= 0
                    ? '填写应缴金额后，估算每月分摊。'
                    : '账期 $days 天 · 折算 ${yuan(amount / days * 30)}/月',
                style: const TextStyle(fontSize: 10.5, color: AppColors.sub),
              ),
            ),
            Text(
              amount == null ? '—' : yuan(amount),
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      _primaryButton('保存账单', _saving ? null : () => _saveBill(account)),
    ];
  }

  /// 房产选择常驻在表单之外，避免空账户时整个表单被替换、无法切换房产。
  Widget _propertyCard(List<PropertyRow> properties, PropertyRow property) {
    return AppCard(
      padding: EdgeInsets.zero,
      child: _formRow('房产', _propertyDropdown(properties, property)),
    );
  }

  Widget _emptyAccounts(PropertyRow property) {
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${property.name}还没有物业费/暖气费账户',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            '出账类账户用于「先记账单、再缴费」。新建一个就能继续记账单。',
            style: TextStyle(fontSize: 9.5, color: AppColors.sub, height: 1.55),
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              Expanded(
                child: _createAccountButton(property, UtilityKind.property),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _createAccountButton(property, UtilityKind.heat),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _createAccountButton(PropertyRow property, UtilityKind kind) {
    return SizedBox(
      height: 40,
      child: OutlinedButton(
        onPressed: _saving ? null : () => _createAccount(property, kind),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.green,
          side: const BorderSide(color: AppColors.line),
          padding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Text(
          '新建${kind.feeLabel}账户',
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Future<void> _createAccount(PropertyRow property, UtilityKind kind) async {
    setState(() => _saving = true);
    try {
      final id = await ref.read(databaseProvider).addAccount(
            propertyId: property.id,
            kind: kind.name,
            name: kind.feeLabel,
            sortOrder: kind == UtilityKind.property ? 4 : 5,
          );
      ref.invalidate(ledgerProvider);
      if (!mounted) return;
      setState(() {
        _accountId = id;
        _saving = false;
      });
      _toast('已为${property.name}新建${kind.feeLabel}账户');
    } catch (error) {
      if (!mounted) return;
      _toast('新建账户失败：$error');
      setState(() => _saving = false);
    }
  }

  void _syncAutoTitle(AccountRow account) {    final kind = utilityKindFromId(account.kind);
    final suggestion =
        '${kind.feeLabel} · ${_periodStart.year}年${_periodStart.month}月';
    final current = _titleController.text.trim();
    if (current.isEmpty || current == _autoTitle) {
      _setTextSilently(_titleController, suggestion);
      _autoTitle = suggestion;
    }
  }

  Future<void> _saveBill(AccountRow account) async {
    final title = _titleController.text.trim();
    final amount = double.tryParse(_amountController.text.trim());
    if (title.isEmpty) {
      _toast('请填写账单名称');
      return;
    }
    if (amount == null || amount <= 0) {
      _toast('请输入正确的应缴金额');
      return;
    }
    if (_periodEnd.isBefore(_periodStart)) {
      _toast('账期结束不能早于开始');
      return;
    }

    setState(() => _saving = true);
    try {
      await ref.read(databaseProvider).addBill(
            accountId: account.id,
            title: title,
            periodStart: LedgerCalc.dateOnly(_periodStart),
            periodEnd: LedgerCalc.dateOnly(_periodEnd),
            amountDue: amount,
            dueDate: LedgerCalc.dateOnly(_dueDate),
          );
      ref.invalidate(ledgerProvider);
      if (!mounted) return;
      Navigator.of(context).pop();
    } on DuplicateBillException catch (error) {
      if (mounted) {
        _toast('已有同一账期的账单，未重复创建：${error.existingTitle}');
        setState(() => _saving = false);
      }
    } catch (error) {
      if (mounted) {
        _toast('保存失败：$error');
        setState(() => _saving = false);
      }
    }
  }

  // ---------------------------------------------------------------- 缴账单

  List<Widget> _payForm(
    List<BillInfo> bills,
    double unpaidTotal,
  ) {
    if (bills.isEmpty) {
      return [
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
          child: const Text(
            '这里还没有账单，先到「记账单」记一张。',
            style: TextStyle(fontSize: 11, color: AppColors.sub),
          ),
        ),
      ];
    }

    final payable = bills.where((info) => info.canPay).toList();
    if (payable.isEmpty) {
      return [
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
          child: const Text(
            '当前账单都已缴清。',
            style: TextStyle(fontSize: 11, color: AppColors.sub),
          ),
        ),
      ];
    }

    BillInfo selected = payable.first;
    for (final info in payable) {
      if (info.bill.id == _billId) {
        selected = info;
        break;
      }
    }
    final bool changed = _billId != selected.bill.id;
    _billId = selected.bill.id;
    if (changed || !_payInitialized) {
      _payInitialized = true;
      _setTextSilently(
        _payController,
        selected.remaining.toStringAsFixed(2),
      );
    }

    final amount = double.tryParse(_payController.text.trim());

    return [
      AppCard(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '共 ${payable.length} 张待缴 · 合计 ${yuan(unpaidTotal)}',
              style: const TextStyle(fontSize: 9.5, color: AppColors.sub),
            ),
            const SizedBox(height: 4),
            for (final info in payable) _billOption(info, info == selected),
          ],
        ),
      ),
      const SizedBox(height: 10),
      AppCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            _formRow('缴费金额', _moneyField(_payController, '0.00')),
            const Divider(height: 1, color: AppColors.lineSoft),
            _formRow('缴费日期', _fullDateText(_payDate, () => _editPayDate())),
            const Divider(height: 1, color: AppColors.lineSoft),
            _formRow(
              '缴费后待缴',
              Text(
                amount == null
                    ? '—'
                    : yuan(math.max(0.0, selected.remaining - amount)),
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF2C2A27),
                ),
              ),
            ),
          ],
        ),
      ),
      if (amount != null && amount > selected.remaining + 0.01) ...[
        const SizedBox(height: 8),
        Text(
          '缴费金额超过待缴 ${yuan(selected.remaining)}，请调整。',
          style: const TextStyle(fontSize: 9.5, color: AppColors.amber),
        ),
      ],
      const SizedBox(height: 12),
      _primaryButton(
        '保存缴费',
        _saving ? null : () => _savePayment(selected, amount),
      ),
    ];
  }

  Widget _billOption(BillInfo info, bool selected) {
    final color = switch (info.status) {
      BillStatus.overdue => AppColors.red,
      BillStatus.partial => AppColors.amber,
      BillStatus.unpaid => AppColors.amber,
      BillStatus.paid => AppColors.green2,
    };
    final background = switch (info.status) {
      BillStatus.overdue => AppColors.redSoft,
      BillStatus.partial => AppColors.amberSoft,
      BillStatus.unpaid => AppColors.amberSoft,
      BillStatus.paid => AppColors.greenSoft,
    };
    final statusText = info.status == BillStatus.overdue
        ? '逾期 ${info.overdueDays} 天'
        : info.status.label;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        setState(() {
          _billId = info.bill.id;
          _payInitialized = true;
          _setTextSilently(
            _payController,
            info.remaining.toStringAsFixed(2),
          );
        });
      },
      child: Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? AppColors.greenSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.green2 : AppColors.line,
          ),
        ),
        child: Row(
          children: [
            UtilityIcon(kind: info.kind, size: 30),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    info.bill.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF2C2A27),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '待缴 ${yuan(info.remaining)} · '
                    '${mmdd(info.bill.periodStart)}–${mmdd(info.bill.periodEnd)}',
                    style: const TextStyle(fontSize: 9, color: AppColors.sub),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            StatusTag(text: statusText, color: color, background: background),
            const SizedBox(width: 4),
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 16,
              color: selected ? AppColors.green2 : const Color(0xFFC9C4BA),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _savePayment(BillInfo info, double? amount) async {
    if (amount == null || amount <= 0) {
      _toast('请输入正确的缴费金额');
      return;
    }
    if (amount > info.remaining + 0.01) {
      _toast('缴费金额不能超过待缴 ${yuan(info.remaining)}');
      return;
    }

    setState(() => _saving = true);
    try {
      await ref.read(databaseProvider).addBillPayment(
            billId: info.bill.id,
            accountId: info.account.id,
            date: LedgerCalc.dateOnly(_payDate),
            amount: amount,
            note: info.bill.title,
          );
      ref.invalidate(ledgerProvider);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        _toast('保存失败：$error');
        setState(() => _saving = false);
      }
    }
  }

  // ---------------------------------------------------------------- 通用控件

  Widget _formRow(String label, Widget value) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11.5, color: Color(0xFF6D6A64)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: value,
            ),
          ),
        ],
      ),
    );
  }

  Widget _propertyDropdown(
    List<PropertyRow> properties,
    PropertyRow property,
  ) {
    return DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: property.id,
        isDense: true,
        icon: const Icon(
          Icons.keyboard_arrow_down_rounded,
          size: 17,
          color: Color(0xFFB7B2AA),
        ),
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: Color(0xFF2C2A27),
        ),
        items: [
          for (final item in properties)
            DropdownMenuItem(value: item.id, child: Text(item.name)),
        ],
        onChanged: (value) {
          if (value == null) return;
          setState(() {
            _propertyId = value;
            _accountId = null;
            _billId = null;
            _payInitialized = false;
          });
        },
      ),
    );
  }

  Widget _accountDropdown(List<AccountRow> accounts, AccountRow account) {
    return DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: account.id,
        isDense: true,
        icon: const Icon(
          Icons.keyboard_arrow_down_rounded,
          size: 17,
          color: Color(0xFFB7B2AA),
        ),
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: Color(0xFF2C2A27),
        ),
        items: [
          for (final item in accounts)
            DropdownMenuItem(
              value: item.id,
              child: Text('${item.name} · 出账'),
            ),
        ],
        onChanged: (value) {
          if (value == null) return;
          setState(() => _accountId = value);
        },
      ),
    );
  }

  Widget _textField(TextEditingController controller, String hint) {
    return SizedBox(
      width: 150,
      child: TextField(
        controller: controller,
        textAlign: TextAlign.right,
        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          border: InputBorder.none,
          contentPadding: EdgeInsets.zero,
          hintStyle: const TextStyle(
            fontSize: 11,
            color: Color(0xFFB7B2AA),
          ),
        ),
      ),
    );
  }

  Widget _moneyField(TextEditingController controller, String hint) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 96,
          child: TextField(
            controller: controller,
            textAlign: TextAlign.right,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF2C2A27),
            ),
            decoration: InputDecoration(
              isDense: true,
              hintText: hint,
              border: InputBorder.none,
              contentPadding: EdgeInsets.zero,
              hintStyle: const TextStyle(
                fontSize: 11.5,
                color: Color(0xFFB7B2AA),
              ),
            ),
          ),
        ),
        const SizedBox(width: 3),
        const Text(
          '元',
          style: TextStyle(fontSize: 11.5, color: Color(0xFFB7B2AA)),
        ),
      ],
    );
  }

  /// 完整日期（含年份），用于账期、截止日、缴费日期。
  Widget _fullDateText(DateTime date, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            DateFormat('yyyy-MM-dd').format(date),
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Color(0xFF2C2A27),
            ),
          ),
          const SizedBox(width: 2),
          const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 16,
            color: Color(0xFFB7B2AA),
          ),
        ],
      ),
    );
  }

  Widget _primaryButton(String label, VoidCallback? onPressed) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.green,
          disabledBackgroundColor: AppColors.green.withValues(alpha: 0.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
        ),
        child: _saving
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
      ),
    );
  }

  Future<void> _editPeriodStart() async {
    final picked = await _pickDate(_periodStart, '账期开始');
    if (picked != null) setState(() => _periodStart = picked);
  }

  Future<void> _editPeriodEnd() async {
    final picked = await _pickDate(_periodEnd, '账期结束');
    if (picked != null) setState(() => _periodEnd = picked);
  }

  Future<void> _editDueDate() async {
    final picked = await _pickDate(_dueDate, '缴费截止日');
    if (picked != null) setState(() => _dueDate = picked);
  }

  Future<void> _editPayDate() async {
    final picked = await _pickDate(_payDate, '缴费日期');
    if (picked != null) setState(() => _payDate = picked);
  }
}
