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

enum _RecordType { snapshot, recharge, billPayment, bill }

class _Record {
  const _Record({
    required this.type,
    required this.id,
    required this.date,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.kind,
    this.note,
    this.periodStart,
    this.periodEnd,
  });

  final _RecordType type;
  final int id;
  final DateTime date;
  final String title;
  final String subtitle;
  final double amount;
  final UtilityKind kind;
  final String? note;

  /// 仅账单有账期。
  final DateTime? periodStart;
  final DateTime? periodEnd;
}

/// 记录历史：充值、缴费、账单、余额快照的查看与修改入口。
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  int _filter = 0;

  static const _filters = ['全部', '充值', '缴费', '账单', '余额'];

  @override
  Widget build(BuildContext context) {
    final ledger = ref.watch(ledgerProvider);

    return Scaffold(
      backgroundColor: AppColors.paper,
      body: SafeArea(
        child: Column(
          children: [
            _topBar(),
            Expanded(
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
                  final records = _records(data)
                      .where((record) => _matches(record))
                      .toList();
                  if (records.isEmpty) {
                    return const EmptyPlaceholder(
                      icon: Icons.receipt_long_rounded,
                      title: '还没有记录',
                      subtitle: '在总览里记一笔，或到账单页缴费后就会出现在这里。',
                    );
                  }
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 30),
                    children: [
                      for (final record in records) ...[
                        _recordCard(record),
                        const SizedBox(height: 7),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        '轻点一条记录即可修改日期、金额，也可以删除。'
                        '删除账单不会删掉已付的钱，只清掉账单本身。',
                        style: const TextStyle(
                          fontSize: 9,
                          color: Color(0xFFA19D96),
                          height: 1.6,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _topBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 12, 0),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
            color: const Color(0xFF45423D),
          ),
          const Text(
            '记录历史',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          for (var index = 0; index < _filters.length; index++) ...[
            if (index > 0) const SizedBox(width: 5),
            GestureDetector(
              onTap: () => setState(() => _filter = index),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: _filter == index ? AppColors.green : AppColors.card,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: _filter == index ? AppColors.green : AppColors.line,
                  ),
                ),
                child: Text(
                  _filters[index],
                  style: TextStyle(
                    fontSize: 9.5,
                    color: _filter == index
                        ? Colors.white
                        : const Color(0xFF5F5C57),
                    fontWeight:
                        _filter == index ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  bool _matches(_Record record) {
    return switch (_filter) {
      1 => record.type == _RecordType.recharge,
      2 => record.type == _RecordType.billPayment,
      3 => record.type == _RecordType.bill,
      4 => record.type == _RecordType.snapshot,
      _ => true,
    };
  }

  List<_Record> _records(LedgerData data) {
    final accountsById = {for (final a in data.accounts) a.id: a};
    final records = <_Record>[];

    for (final snapshot in data.snapshots) {
      final account = accountsById[snapshot.accountId];
      if (account == null) continue;
      records.add(
        _Record(
          type: _RecordType.snapshot,
          id: snapshot.id,
          date: LedgerCalc.dateOnly(snapshot.date),
          title: '${account.name} · 余额',
          subtitle: '余额快照',
          amount: snapshot.balance,
          kind: utilityKindFromId(account.kind),
          note: snapshot.note,
        ),
      );
    }

    for (final payment in data.payments) {
      final account = accountsById[payment.accountId];
      if (account == null) continue;
      if (payment.type != 'recharge' && payment.type != 'bill_payment') {
        continue;
      }
      records.add(
        _Record(
          type: payment.type == 'recharge'
              ? _RecordType.recharge
              : _RecordType.billPayment,
          id: payment.id,
          date: LedgerCalc.dateOnly(payment.date),
          title: payment.note?.isNotEmpty == true
              ? payment.note!
              : '${account.name} · ${payment.type == 'recharge' ? '充值' : '缴费'}',
          subtitle:
              '${account.name} · ${payment.type == 'recharge' ? '充值' : '缴账单'}',
          amount: payment.amount,
          kind: utilityKindFromId(account.kind),
          note: payment.note,
        ),
      );
    }

    for (final bill in data.bills) {
      final account = accountsById[bill.accountId];
      if (account == null) continue;
      records.add(
        _Record(
          type: _RecordType.bill,
          id: bill.id,
          date: LedgerCalc.dateOnly(bill.dueDate),
          title: bill.title,
          subtitle:
              '${account.name} · 账期 ${mmdd(bill.periodStart)}–${mmdd(bill.periodEnd)}',
          amount: bill.amountDue,
          kind: utilityKindFromId(account.kind),
          periodStart: LedgerCalc.dateOnly(bill.periodStart),
          periodEnd: LedgerCalc.dateOnly(bill.periodEnd),
        ),
      );
    }

    records.sort((a, b) {
      final byDate = b.date.compareTo(a.date);
      if (byDate != 0) return byDate;
      return b.id.compareTo(a.id);
    });
    return records;
  }

  Widget _recordCard(_Record record) {
    final label = switch (record.type) {
      _RecordType.snapshot => '余额',
      _RecordType.recharge => '充值',
      _RecordType.billPayment => '缴费',
      _RecordType.bill => '账单',
    };
    final color = switch (record.type) {
      _RecordType.snapshot => AppColors.blue,
      _RecordType.recharge => AppColors.green2,
      _RecordType.billPayment => AppColors.purple,
      _RecordType.bill => AppColors.amber,
    };

    return AppCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      onTap: () => _openEditor(record),
      child: Row(
        children: [
          UtilityIcon(kind: record.kind, size: 28, iconSize: 15),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  record.title,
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
                  '${mmdd(record.date)} · ${record.subtitle}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 9, color: AppColors.sub),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                yuan(record.amount),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 8.5,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openEditor(_Record record) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _RecordEditorSheet(record: record),
    );
    if (changed == true) ref.invalidate(ledgerProvider);
  }
}

/// 记录编辑面板：按记录类型展示可改字段，支持删除。
class _RecordEditorSheet extends ConsumerStatefulWidget {
  const _RecordEditorSheet({required this.record});

  final _Record record;

  @override
  ConsumerState<_RecordEditorSheet> createState() =>
      _RecordEditorSheetState();
}

class _RecordEditorSheetState extends ConsumerState<_RecordEditorSheet> {
  late DateTime _date = widget.record.date;
  late DateTime _periodStart = _date;
  late DateTime _periodEnd = _date;
  late final TextEditingController _amount =
      TextEditingController(text: widget.record.amount.toStringAsFixed(2));
  late final TextEditingController _title =
      TextEditingController(text: widget.record.title);
  late final TextEditingController _note =
      TextEditingController(text: widget.record.note ?? '');
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final record = widget.record;
    _periodStart = record.periodStart ?? record.date;
    _periodEnd = record.periodEnd ?? record.date;
  }

  @override
  void dispose() {
    _amount.dispose();
    _title.dispose();
    _note.dispose();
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
            _sheetTitle(),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          ..._fields(),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    onPressed: _saving ? null : _delete,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.red,
                      side: const BorderSide(color: AppColors.line),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                    child: const Text(
                      '删除',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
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
        ],
      ),
    );
  }

  String _sheetTitle() {
    return switch (widget.record.type) {
      _RecordType.snapshot => '编辑余额记录',
      _RecordType.recharge => '编辑充值',
      _RecordType.billPayment => '编辑缴费',
      _RecordType.bill => '编辑账单',
    };
  }

  List<Widget> _fields() {
    final isBill = widget.record.type == _RecordType.bill;
    return [
      if (isBill) ...[
        _field('账单名称', TextField(
          controller: _title,
          textAlign: TextAlign.right,
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
          decoration: const InputDecoration(
            isDense: true,
            border: InputBorder.none,
            contentPadding: EdgeInsets.zero,
          ),
        )),
        _field(
          '账期开始',
          _dateButton(_periodStart, (picked) => setState(() => _periodStart = picked)),
        ),
        _field(
          '账期结束',
          _dateButton(_periodEnd, (picked) => setState(() => _periodEnd = picked)),
        ),
      ],
      _field(
        isBill ? '应缴金额' : (_recordIsAmountBalance() ? '账户余额' : '金额'),
        TextField(
          controller: _amount,
          textAlign: TextAlign.right,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
          decoration: const InputDecoration(
            isDense: true,
            border: InputBorder.none,
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ),
      _field(
        isBill ? '缴费截止' : '日期',
        _dateButton(_date, (picked) => setState(() => _date = picked)),
      ),
      if (!isBill)
        _field(
          '备注',
          TextField(
            controller: _note,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
            decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.zero,
              hintText: '可留空',
              hintStyle: TextStyle(fontSize: 11, color: Color(0xFFB7B2AA)),
            ),
          ),
        ),
    ];
  }

  bool _recordIsAmountBalance() => widget.record.type == _RecordType.snapshot;

  Widget _field(String label, Widget value) {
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

  Widget _dateButton(DateTime value, ValueChanged<DateTime> onPicked) {
    return GestureDetector(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: value,
          firstDate: DateTime(2020),
          lastDate: DateTime(2100),
        );
        if (picked != null) onPicked(picked);
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            DateFormat('yyyy-MM-dd').format(value),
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

  Future<void> _save() async {
    final amount = double.tryParse(_amount.text.trim());
    if (amount == null || amount < 0) {
      _toast('请输入正确的金额');
      return;
    }
    if (widget.record.type == _RecordType.bill && _title.text.trim().isEmpty) {
      _toast('请填写账单名称');
      return;
    }

    setState(() => _saving = true);
    final db = ref.read(databaseProvider);
    try {
      switch (widget.record.type) {
        case _RecordType.snapshot:
          await db.updateSnapshot(
            id: widget.record.id,
            date: LedgerCalc.dateOnly(_date),
            balance: amount,
            note: _note.text.trim().isEmpty ? null : _note.text.trim(),
          );
        case _RecordType.recharge:
        case _RecordType.billPayment:
          await db.updatePayment(
            id: widget.record.id,
            date: LedgerCalc.dateOnly(_date),
            amount: amount,
            note: _note.text.trim().isEmpty ? null : _note.text.trim(),
          );
        case _RecordType.bill:
          await db.updateBill(
            id: widget.record.id,
            title: _title.text.trim(),
            periodStart: LedgerCalc.dateOnly(_periodStart),
            periodEnd: LedgerCalc.dateOnly(_periodEnd),
            amountDue: amount,
            dueDate: LedgerCalc.dateOnly(_date),
          );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      _toast('保存失败：$error');
      setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('删除${_sheetTitle().replaceFirst('编辑', '')}？'),
        content: Text(
          widget.record.type == _RecordType.bill
              ? '账单会被删除，已缴的钱保留为缴费记录。'
              : '删除后这条记录不再参与统计。',
          style: const TextStyle(fontSize: 11.5),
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
              style: TextStyle(color: AppColors.red),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _saving = true);
    final db = ref.read(databaseProvider);
    try {
      switch (widget.record.type) {
        case _RecordType.snapshot:
          await db.deleteSnapshot(widget.record.id);
        case _RecordType.recharge:
        case _RecordType.billPayment:
          await db.deletePayment(widget.record.id);
        case _RecordType.bill:
          await db.deleteBill(widget.record.id);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      _toast('删除失败：$error');
      setState(() => _saving = false);
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
