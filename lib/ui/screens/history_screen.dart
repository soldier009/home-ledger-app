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

enum _RecordType { snapshot, recharge, billPayment, bill, reading }

class _Record {
  const _Record({
    required this.type,
    required this.id,
    required this.date,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.kind,
    required this.propertyId,
    required this.accountId,
    this.note,
    this.periodStart,
    this.periodEnd,
    this.amountText,
  });

  final _RecordType type;
  final int id;
  final DateTime date;
  final String title;
  final String subtitle;
  final double amount;
  final UtilityKind kind;

  /// 记录所属房产，用于按房产筛选。
  final String propertyId;

  /// 记录所属账户，编辑时可以改到别的账户。
  final String accountId;
  final String? note;

  /// 仅账单有账期。
  final DateTime? periodStart;
  final DateTime? periodEnd;

  /// 抄表读数的单位不是金额，单独给展示文本。
  final String? amountText;
}

/// 记录历史：充值、缴费、账单、余额快照的查看与修改入口。
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  int _filter = 0;
  int _range = 0;
  String _propertyId = '';

  static const _filters = ['全部', '充值', '缴费', '账单', '余额', '抄表'];
  static const _ranges = ['全部时间', '本月', '近三月', '今年'];

  @override
  Widget build(BuildContext context) {
    final ledger = ref.watch(ledgerProvider);
    final properties = switch (ledger) {
      AsyncData(:final value) => value.properties,
      _ => const <PropertyRow>[],
    };

    return Scaffold(
      backgroundColor: AppColors.paper,
      body: SafeArea(
        child: Column(
          children: [
            _topBar(properties),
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
                  final propertyId =
                      _propertyExists(data.properties) ? _propertyId : '';
                  final records = _records(data)
                      .where((record) =>
                          _matches(record, propertyId) && _inRange(record.date))
                      .toList();
                  if (records.isEmpty) {
                    return EmptyPlaceholder(
                      icon: Icons.receipt_long_rounded,
                      title: _filtered ? '没有符合条件的记录' : '还没有记录',
                      subtitle: _filtered
                          ? '换一个类型、房产或时间段试试。'
                          : '在总览里记一笔，或到账单页缴费后就会出现在这里。',
                    );
                  }
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 30),
                    children: [
                      for (final record in records) ...[
                        _recordCard(record),
                        const SizedBox(height: 7),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        '轻点一条记录即可修改日期、金额或读数，也可以删除。'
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

  bool get _filtered => _filter != 0 || _range != 0 || _propertyId.isNotEmpty;

  String _propertyLabel(List<PropertyRow> properties) {
    if (_propertyId.isEmpty) return '全部房产';
    for (final item in properties) {
      if (item.id == _propertyId) return item.name;
    }
    return '全部房产';
  }

  Widget _topBar(List<PropertyRow> properties) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 18, 0),
          child: Row(
            children: [
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
                color: const Color(0xFF45423D),
              ),
              const SizedBox(width: 6),
              const Text(
                '记录历史',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              _propertyButton(properties),
              const SizedBox(width: 5),
              _pill(
                key: const ValueKey('history-range'),
                label: _ranges[_range],
                active: _range != 0,
                onTap: _pickRange,
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 26,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            itemCount: _filters.length,
            separatorBuilder: (_, _) => const SizedBox(width: 5),
            itemBuilder: (_, index) => Center(child: _filterChip(index)),
          ),
        ),
      ],
    );
  }

  Widget _pill({
    required String label,
    required bool active,
    required VoidCallback onTap,
    Key? key,
  }) {
    return GestureDetector(
      key: key,
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: active ? AppColors.greenSoft : AppColors.card,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: active ? AppColors.greenSoft : AppColors.line,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 72),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  color: active ? AppColors.green2 : const Color(0xFF5F5C57),
                ),
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.expand_more_rounded,
              size: 13,
              color: active ? AppColors.green2 : const Color(0xFF9C978F),
            ),
          ],
        ),
      ),
    );
  }

  bool _propertyExists(List<PropertyRow> properties) =>
      properties.any((item) => item.id == _propertyId);

  Widget _propertyButton(List<PropertyRow> properties) {
    return _pill(
      key: const ValueKey('history-property'),
      label: _propertyLabel(properties),
      active: _propertyExists(properties),
      onTap: () => _pickProperty(properties),
    );
  }

  Future<void> _pickProperty(List<PropertyRow> properties) async {
    final picked = await showModalBottomSheet<String>(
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
              '选择房产',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            for (final option in [
              const (id: '', name: '全部房产'),
              for (final item in properties) (id: item.id, name: item.name),
            ])
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(sheetContext).pop(option.id),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: AppColors.lineSoft)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          option.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                      if (_propertyId == option.id)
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
    if (picked != null && picked != _propertyId) {
      setState(() => _propertyId = picked);
    }
  }

  Widget _filterChip(int index) {
    final selected = _filter == index;
    return GestureDetector(
      key: ValueKey('history-filter-$index'),
      onTap: () => setState(() => _filter = index),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? AppColors.green : AppColors.card,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: selected ? AppColors.green : AppColors.line),
        ),
        child: Text(
          _filters[index],
          style: TextStyle(
            fontSize: 9.5,
            color: selected ? Colors.white : const Color(0xFF5F5C57),
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }

  Future<void> _pickRange() async {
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
              '时间范围',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            for (var index = 0; index < _ranges.length; index++)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(sheetContext).pop(index),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: AppColors.lineSoft)),
                  ),
                  child: Row(
                    children: [
                      Text(_ranges[index], style: const TextStyle(fontSize: 12.5)),
                      const Spacer(),
                      if (_range == index)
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
    if (picked != null && picked != _range) setState(() => _range = picked);
  }

  bool _inRange(DateTime date) {
    final now = DateTime.now();
    return switch (_range) {
      1 => date.year == now.year && date.month == now.month,
      2 => !date.isBefore(DateTime(now.year, now.month - 2, 1)),
      3 => date.year == now.year,
      _ => true,
    };
  }

  bool _matches(_Record record, String propertyId) {
    if (propertyId.isNotEmpty && record.propertyId != propertyId) return false;
    return switch (_filter) {
      1 => record.type == _RecordType.recharge,
      2 => record.type == _RecordType.billPayment,
      3 => record.type == _RecordType.bill,
      4 => record.type == _RecordType.snapshot,
      5 => record.type == _RecordType.reading,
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
          propertyId: account.propertyId,
          accountId: account.id,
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
          propertyId: account.propertyId,
          accountId: account.id,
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
          propertyId: account.propertyId,
          accountId: account.id,
          periodStart: LedgerCalc.dateOnly(bill.periodStart),
          periodEnd: LedgerCalc.dateOnly(bill.periodEnd),
        ),
      );
    }

    for (final reading in data.readings) {
      final account = accountsById[reading.accountId];
      if (account == null) continue;
      final kind = utilityKindFromId(account.kind);
      records.add(
        _Record(
          type: _RecordType.reading,
          id: reading.id,
          date: LedgerCalc.dateOnly(reading.date),
          title: '${account.name} · 抄表',
          subtitle: '累计读数',
          amount: reading.cumulative,
          kind: kind,
          propertyId: reading.propertyId,
          accountId: account.id,
          note: reading.note,
          amountText:
              '${reading.cumulative.toStringAsFixed(1)}${kind.unit.isEmpty ? '' : ' ${kind.unit}'}',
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
      _RecordType.reading => '抄表',
    };
    final color = switch (record.type) {
      _RecordType.snapshot => AppColors.blue,
      _RecordType.recharge => AppColors.green2,
      _RecordType.billPayment => AppColors.purple,
      _RecordType.bill => AppColors.amber,
      _RecordType.reading => AppColors.orange,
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
                record.amountText ?? yuan(record.amount),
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
  late String _accountId = widget.record.accountId;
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
      _RecordType.reading => '编辑抄表',
    };
  }

  List<Widget> _fields() {
    final isBill = widget.record.type == _RecordType.bill;
    final isReading = widget.record.type == _RecordType.reading;
    if (isReading) {
      return [
        _accountField(),
        _field(
          '累计读数',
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
          '抄表日期',
          _dateButton(_date, (picked) => setState(() => _date = picked)),
        ),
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
        const SizedBox(height: 8),
        const Text(
          '修改读数只影响校准推算，不会改动账户余额。',
          style: TextStyle(fontSize: 9, color: AppColors.sub, height: 1.5),
        ),
      ];
    }
    return [
      _accountField(),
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

  /// 所属账户行：显示「房产 · 账户」，点开可以改到别的账户。
  Widget _accountField() {
    final data = ref.watch(ledgerProvider).asData?.value;
    final accounts = data?.accounts ?? const <AccountRow>[];
    final properties = data?.properties ?? const <PropertyRow>[];
    final accountsById = {for (final item in accounts) item.id: item};
    final propertiesById = {for (final item in properties) item.id: item};

    final account = accountsById[_accountId];
    final property = account == null ? null : propertiesById[account.propertyId];
    final text = account == null
        ? '未指定'
        : '${property?.name ?? '已删除房产'} · ${account.name}';

    return _field(
      '所属账户',
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _saving ? null : _pickAccount,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                text,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF2C2A27),
                ),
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
      ),
    );
  }

  Future<void> _pickAccount() async {
    final data = ref.read(ledgerProvider).asData?.value;
    if (data == null) return;
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            children: [
              const Text(
                '改到哪个账户',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              const Text(
                '保存后这条记录会移到所选账户，统计也归到对应房产。',
                style: TextStyle(fontSize: 10, color: AppColors.sub, height: 1.6),
              ),
              for (final property in data.properties) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 2),
                  child: Text(
                    property.name,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: AppColors.sub,
                    ),
                  ),
                ),
                for (final account in data.accounts)
                  if (account.propertyId == property.id)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        account.name,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      trailing: account.id == _accountId
                          ? const Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: AppColors.green,
                            )
                          : null,
                      onTap: () => Navigator.of(sheetContext).pop(account.id),
                    ),
              ],
            ],
          ),
        ),
      ),
    );
    if (picked == null || picked == _accountId || !mounted) return;
    setState(() => _accountId = picked);
  }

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
    final data = ref.read(ledgerProvider).asData?.value;
    String? accountPropertyId;
    if (data != null) {
      for (final account in data.accounts) {
        if (account.id == _accountId) {
          accountPropertyId = account.propertyId;
          break;
        }
      }
    }
    try {
      switch (widget.record.type) {
        case _RecordType.snapshot:
          await db.updateSnapshot(
            id: widget.record.id,
            date: LedgerCalc.dateOnly(_date),
            balance: amount,
            note: _note.text.trim().isEmpty ? null : _note.text.trim(),
            accountId: _accountId,
          );
        case _RecordType.recharge:
        case _RecordType.billPayment:
          await db.updatePayment(
            id: widget.record.id,
            date: LedgerCalc.dateOnly(_date),
            amount: amount,
            note: _note.text.trim().isEmpty ? null : _note.text.trim(),
            accountId: _accountId,
          );
        case _RecordType.bill:
          await db.updateBill(
            id: widget.record.id,
            title: _title.text.trim(),
            periodStart: LedgerCalc.dateOnly(_periodStart),
            periodEnd: LedgerCalc.dateOnly(_periodEnd),
            amountDue: amount,
            dueDate: LedgerCalc.dateOnly(_date),
            accountId: _accountId,
          );
        case _RecordType.reading:
          await db.updateReading(
            id: widget.record.id,
            date: LedgerCalc.dateOnly(_date),
            cumulative: amount,
            note: _note.text.trim().isEmpty ? null : _note.text.trim(),
            accountId: _accountId,
            propertyId: accountPropertyId,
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
        case _RecordType.reading:
          await db.deleteReading(widget.record.id);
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
