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
import 'bill_screen.dart';

class RecordScreen extends ConsumerStatefulWidget {
  const RecordScreen({
    super.key,
    this.initialPropertyId,
    this.initialKind,
    this.initialAccountId,
  });

  final String? initialPropertyId;
  final UtilityKind? initialKind;
  final String? initialAccountId;

  @override
  ConsumerState<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends ConsumerState<RecordScreen> {
  int _tab = 0;
  String? _propertyId;
  String? _accountId;
  DateTime _date = DateTime.now();
  bool _saving = false;

  final _balanceController = TextEditingController();
  final _amountController = TextEditingController();
  final _readingController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _propertyId = widget.initialPropertyId;
    _accountId = widget.initialAccountId;
    _balanceController.addListener(_refresh);
    _amountController.addListener(_refresh);
    _readingController.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _balanceController.removeListener(_refresh);
    _amountController.removeListener(_refresh);
    _readingController.removeListener(_refresh);
    _balanceController.dispose();
    _amountController.dispose();
    _readingController.dispose();
    super.dispose();
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      helpText: '选择记录日期',
    );
    if (picked != null) {
      setState(() => _date = picked);
    }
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
          data: _buildForm,
        ),
      ),
    );
  }

  Widget _buildForm(LedgerData data) {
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

    final accounts = data.accounts
        .where((account) =>
            account.propertyId == property.id &&
            account.settlementMode == 'prepaid')
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    AccountRow? account;
    for (final item in accounts) {
      if (item.id == _accountId) {
        account = item;
        break;
      }
    }
    if (account == null && widget.initialKind != null) {
      for (final item in accounts) {
        if (item.kind == widget.initialKind!.name) {
          account = item;
          break;
        }
      }
    }
    account ??= accounts.isEmpty ? null : accounts.first;
    _accountId = account?.id;

    return Column(
      children: [
        _topBar(),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 28),
            children: [
              _segmented(),
              const SizedBox(height: 10),
              _hint(),
              const SizedBox(height: 12),
              if (account == null)
                AppCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 18,
                  ),
                  child: Text(
                    '${property.name}还没有预存账户，先在「房产」里添加水/电/气账户。',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.sub,
                    ),
                  ),
                )
              else ...[
                _formCard(data, property, accounts, account),
                const SizedBox(height: 10),
                ..._preview(data, account),
                const SizedBox(height: 1),
                _note(),
                const SizedBox(height: 12),
                _primaryButton(account),
              ],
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
            '记一笔',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => BillScreen(initialPropertyId: _propertyId),
              ),
            ),
            child: const Text(
              '账单',
              style: TextStyle(fontSize: 11, color: AppColors.green2),
            ),
          ),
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
    const labels = ['记余额', '充值', '抄表校准'];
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

  Widget _hint() {
    final text = switch (_tab) {
      0 => '水、电、气看不到明细，用余额快照反推扣费。日期选你实际看到余额的那天，随时可记、可补录。',
      1 => '充值单独记账，余额反推时会自动加回，避免被误算成消耗。',
      _ => '抄表读数用于校准余额反推。读数只做校准，不会改变余额。',
    };
    return Text(
      text,
      style: const TextStyle(
        fontSize: 9.5,
        color: AppColors.sub,
        height: 1.55,
      ),
    );
  }

  Widget _formCard(
    LedgerData data,
    PropertyRow property,
    List<AccountRow> accounts,
    AccountRow account,
  ) {
    final rows = <Widget>[
      _formRow('房产', _propertyDropdown(data, property)),
      _formRow('账户', _accountDropdown(accounts, account)),
      _formRow('记录日期', _datePicker()),
      if (_tab == 0)
        _formRow(
          '当前余额',
          _moneyField(_balanceController, '0.00'),
        ),
      if (_tab == 1)
        _formRow(
          '充值金额',
          _moneyField(_amountController, '0.00'),
        ),
      if (_tab == 2)
        _formRow(
          '本次读数',
          _numberField(_readingController, '0'),
        ),
    ];

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var index = 0; index < rows.length; index++) ...[
            if (index > 0)
              const Divider(height: 1, color: AppColors.lineSoft),
            rows[index],
          ],
        ],
      ),
    );
  }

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

  Widget _propertyDropdown(LedgerData data, PropertyRow property) {
    final properties =
        data.properties.where((item) => !item.archived).toList();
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
              child: Text('${item.name} · 预存'),
            ),
        ],
        onChanged: (value) {
          if (value == null) return;
          setState(() => _accountId = value);
        },
      ),
    );
  }

  Widget _datePicker() {
    return GestureDetector(
      onTap: _pickDate,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            DateFormat('yyyy-MM-dd').format(_date),
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF2C2A27),
            ),
          ),
          const SizedBox(width: 5),
          const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 17,
            color: Color(0xFFB7B2AA),
          ),
        ],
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

  Widget _numberField(TextEditingController controller, String hint) {
    return SizedBox(
      width: 110,
      child: TextField(
        controller: controller,
        textAlign: TextAlign.right,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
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
    );
  }

  List<Widget> _preview(LedgerData data, AccountRow account) {
    if (_tab == 0) return [_snapshotPreview(data, account)];
    if (_tab == 1) return [_rechargePreview()];
    return [_readingPreview(data, account)];
  }

  Widget _snapshotPreview(LedgerData data, AccountRow account) {
    final day = LedgerCalc.dateOnly(_date);
    final snapshots = LedgerCalc.snapshotsFor(data, account.id)
        .where((snapshot) =>
            LedgerCalc.dateOnly(snapshot.date).isBefore(day))
        .toList();
    final last = snapshots.isEmpty ? null : snapshots.last;

    if (last == null) {
      return AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Text(
          '这是 ${account.name} 的第一个余额点，保存后会作为起始快照。',
          style: const TextStyle(fontSize: 11, color: AppColors.sub),
        ),
      );
    }

    final lastDay = LedgerCalc.dateOnly(last.date);
    var recharge = 0.0;
    for (final payment in data.payments) {
      if (payment.accountId != account.id || payment.type != 'recharge') {
        continue;
      }
      final paymentDay = LedgerCalc.dateOnly(payment.date);
      if (paymentDay.isAfter(lastDay) && !paymentDay.isAfter(day)) {
        recharge += payment.amount;
      }
    }

    final balance = double.tryParse(_balanceController.text.trim());
    final days = LedgerCalc.daysBetween(last.date, day);

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '上次记录 ${mmdd(last.date)} · ${yuan(last.balance)}'
            ' · 期间充值 ${yuan(recharge)}',
            style: const TextStyle(fontSize: 9.5, color: AppColors.sub),
          ),
          const SizedBox(height: 6),
          if (balance == null)
            const Text(
              '输入当前余额后，自动推算这段区间的扣费。',
              style: TextStyle(fontSize: 11, color: AppColors.sub),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '推算扣费（${mmdd(last.date)}–${mmdd(day)} · $days 天）',
                        style: const TextStyle(
                          fontSize: 9.5,
                          color: AppColors.sub,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        yuan(last.balance + recharge - balance),
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.8,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text(
                      '日均',
                      style: TextStyle(fontSize: 9.5, color: AppColors.sub),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      days <= 0
                          ? '—'
                          : yuan(
                              (last.balance + recharge - balance) /
                                  (days <= 0 ? 1 : days),
                            ),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: utilityKindFromId(account.kind).color,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          if (balance != null &&
              last.balance + recharge - balance < -0.01) ...[
            const SizedBox(height: 6),
            const Text(
              '扣费为负，说明这期间有未记录的充值，建议到「充值」补记。',
              style: TextStyle(fontSize: 9.5, color: AppColors.amber),
            ),
          ],
        ],
      ),
    );
  }

  Widget _rechargePreview() {
    final amount = double.tryParse(_amountController.text.trim());
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '充值金额',
            style: TextStyle(fontSize: 9.5, color: AppColors.sub),
          ),
          const SizedBox(height: 2),
          Text(
            amount == null ? '待填写' : yuan(amount),
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.6,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            '保存后，这笔钱会加入区间扣费的反推：区间扣费 = 期初余额 + 充值 − 期末余额。',
            style: TextStyle(
              fontSize: 9.5,
              color: AppColors.sub,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _readingPreview(LedgerData data, AccountRow account) {
    final last = LedgerCalc.lastReading(data, account.id);
    final value = double.tryParse(_readingController.text.trim());
    final kind = utilityKindFromId(account.kind);

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            last == null
                ? '首次抄表，保存后作为起始读数。'
                : '上次 ${mmdd(last.date)} 读数 '
                    '${NumberFormat('#,##0.##').format(last.cumulative)} ${kind.unit}',
            style: const TextStyle(fontSize: 9.5, color: AppColors.sub),
          ),
          if (last != null) ...[
            const SizedBox(height: 6),
            if (value == null)
              const Text(
                '输入本次读数后，自动计算两个读数之间的用量。',
                style: TextStyle(fontSize: 11, color: AppColors.sub),
              )
            else if (value < last.cumulative)
              const Text(
                '本次读数不能小于上次读数。',
                style: TextStyle(fontSize: 11, color: AppColors.red),
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '本次用量',
                          style: TextStyle(
                            fontSize: 9.5,
                            color: AppColors.sub,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: NumberFormat('#,##0.##')
                                    .format(value - last.cumulative),
                                style: const TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.6,
                                ),
                              ),
                              TextSpan(
                                text: ' ${kind.unit}',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: AppColors.sub,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text(
                        '按单价估算',
                        style: TextStyle(
                          fontSize: 9.5,
                          color: AppColors.sub,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        yuan((value - last.cumulative) * kind.tariff),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: kind.color,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }

  Widget _note() {
    final text = switch (_tab) {
      0 => '中途若有充值，请到「充值」补记，否则会被算进扣费；差额较大时用「抄表校准」核对。',
      1 => '充值日期尽量选实际扣款那天，曲线和区间会更准确。',
      _ => '读数只用于校准，不会改变余额或扣费。建议每月固定日期抄一次。',
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: AppColors.line),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 9.5,
          color: AppColors.sub,
          height: 1.55,
        ),
      ),
    );
  }

  Widget _primaryButton(AccountRow account) {
    final label = switch (_tab) {
      0 => '保存余额快照',
      1 => '保存充值记录',
      _ => '保存抄表读数',
    };

    return SizedBox(
      width: double.infinity,
      height: 48,
      child: FilledButton(
        onPressed: _saving ? null : () => _save(account),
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

  Future<void> _save(AccountRow account) async {
    if (_tab == 0) {
      final balance = double.tryParse(_balanceController.text.trim());
      if (balance == null || balance < 0) {
        _toast('请输入正确的当前余额');
        return;
      }
      await _run(() async {
        await ref.read(databaseProvider).addSnapshot(
              accountId: account.id,
              date: LedgerCalc.dateOnly(_date),
              balance: balance,
            );
        _toast('已保存 ${account.name} 余额快照');
      });
      return;
    }

    if (_tab == 1) {
      final amount = double.tryParse(_amountController.text.trim());
      if (amount == null || amount <= 0) {
        _toast('请输入正确的充值金额');
        return;
      }
      await _run(() async {
        await ref.read(databaseProvider).addPayment(
              accountId: account.id,
              type: 'recharge',
              date: LedgerCalc.dateOnly(_date),
              amount: amount,
            );
        _toast('已保存 ${account.name} 充值 ${yuan(amount)}');
      });
      return;
    }

    final reading = double.tryParse(_readingController.text.trim());
    if (reading == null || reading < 0) {
      _toast('请输入正确的抄表读数');
      return;
    }
    final last = LedgerCalc.lastReading(
      await ref.read(databaseProvider).loadAll(),
      account.id,
    );
    if (last != null && reading < last.cumulative) {
      _toast('本次读数不能小于上次读数');
      return;
    }

    await _run(() async {
      await ref.read(databaseProvider).addReading(
            accountId: account.id,
            propertyId: account.propertyId,
            date: LedgerCalc.dateOnly(_date),
            cumulative: reading,
          );
      _toast('已保存 ${account.name} 抄表读数');
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _saving = true);
    try {
      await action();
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
}
