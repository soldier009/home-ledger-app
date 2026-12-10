import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/providers.dart';
import '../../domain/calc.dart';
import '../../domain/money.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'property_detail_screen.dart';

/// 房产：多套房的入口，点进去管理账户、账单与缴费。
class PropertyScreen extends ConsumerWidget {
  const PropertyScreen({super.key});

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
    final active = data.properties.where((p) => !p.archived).toList();
    final archived = data.properties.where((p) => p.archived).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 110),
      children: [
        Row(
          children: [
            const Text(
              '房产',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
              ),
            ),
            const Spacer(),
            GestureDetector(
              onTap: () => _openCreate(context, ref),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                decoration: BoxDecoration(
                  color: AppColors.green,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_rounded, size: 14, color: Colors.white),
                    SizedBox(width: 3),
                    Text(
                      '新房',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Text(
          '每套房可以有多块表、多张账单。轻点进入，管理账户、缴费和历史记录。',
          style: TextStyle(fontSize: 9.5, color: AppColors.sub, height: 1.55),
        ),
        const SizedBox(height: 12),
        if (active.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: EmptyPlaceholder(
              icon: Icons.apartment_rounded,
              title: '还没有房产',
              subtitle: '先新建一套房子，再添加电表、水表、物业费等账户。',
            ),
          )
        else
          for (final property in active) ...[
            _propertyCard(context, data, property, today),
            const SizedBox(height: 9),
          ],
        if (archived.isNotEmpty) ...[
          SectionHeader(title: '已归档', trailing: _hint('${archived.length} 套')),
          for (final property in archived) ...[
            _archivedRow(context, ref, property),
            const SizedBox(height: 7),
          ],
        ],
      ],
    );
  }

  Widget _propertyCard(
    BuildContext context,
    LedgerData data,
    PropertyRow property,
    DateTime today,
  ) {
    final accounts =
        data.accounts.where((a) => a.propertyId == property.id).toList();

    var balance = 0.0;
    for (final account in accounts) {
      if (account.settlementMode != 'prepaid') continue;
      balance += LedgerCalc.balanceInfo(data, account, today).balance;
    }

    final summary = LedgerCalc.monthlySummary(data, property.id, today);
    final bills = LedgerCalc.billsFor(data, property.id, today);
    final unpaid = bills
        .where((info) => info.canPay)
        .fold<double>(0, (sum, info) => sum + info.remaining);

    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PropertyDetailScreen(propertyId: property.id),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        property.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    StatusTag(
                      text: property.roleLabel,
                      color: AppColors.green2,
                      background: AppColors.greenSoft,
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
          if (property.address?.isNotEmpty == true) ...[
            const SizedBox(height: 3),
            Text(
              property.address!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 9.5, color: AppColors.sub),
            ),
          ],
          const SizedBox(height: 11),
          Row(
            children: [
              Expanded(
                child: _metric('预存余额', yuan(balance), AppColors.green2),
              ),
              Expanded(
                child: _metric('本月消耗', yuan(summary.total), AppColors.ink),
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
          const SizedBox(height: 9),
          Text(
            '${accounts.length} 个账户 · '
            '${bills.where((info) => info.canPay).length} 张待缴账单',
            style: const TextStyle(fontSize: 9, color: Color(0xFFA19D96)),
          ),
        ],
      ),
    );
  }

  Widget _metric(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 9, color: AppColors.sub),
        ),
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

  Widget _archivedRow(BuildContext context, WidgetRef ref, PropertyRow property) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              property.name,
              style: const TextStyle(fontSize: 11.5, color: AppColors.sub),
            ),
          ),
          TextButton(
            onPressed: () async {
              await ref.read(databaseProvider).setPropertyArchived(property.id, false);
              ref.invalidate(ledgerProvider);
            },
            child: const Text(
              '恢复',
              style: TextStyle(fontSize: 10.5, color: AppColors.green2),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openCreate(BuildContext context, WidgetRef ref) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const PropertyFormSheet(),
    );
    if (changed == true) ref.invalidate(ledgerProvider);
  }

  Widget _hint(String text) => Text(
        text,
        style: const TextStyle(
          fontSize: 9,
          color: Color(0xFFA19D96),
        ),
      );
}

/// 新建 / 编辑房产。传 [property] 即为编辑。
class PropertyFormSheet extends ConsumerStatefulWidget {
  const PropertyFormSheet({super.key, this.property});

  final PropertyRow? property;

  @override
  ConsumerState<PropertyFormSheet> createState() => _PropertyFormSheetState();
}

class _PropertyFormSheetState extends ConsumerState<PropertyFormSheet> {
  static const _roles = ['自住', '出租', '老家', '办公'];

  late final TextEditingController _name =
      TextEditingController(text: widget.property?.name ?? '');
  late final TextEditingController _address =
      TextEditingController(text: widget.property?.address ?? '');
  late String _role = widget.property?.roleLabel ?? _roles.first;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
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
            widget.property == null ? '新建房产' : '编辑房产',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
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
                hintText: '如：自住房',
                hintStyle: TextStyle(fontSize: 11, color: Color(0xFFB7B2AA)),
              ),
            ),
          ),
          _row(
            '地址',
            TextField(
              controller: _address,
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
          _row(
            '用途',
            Wrap(
              spacing: 6,
              children: [
                for (final role in _roles)
                  GestureDetector(
                    onTap: () => setState(() => _role = role),
                    child: Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: _role == role
                            ? AppColors.green
                            : AppColors.greenSoft,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        role,
                        style: TextStyle(
                          fontSize: 9.5,
                          color: _role == role ? Colors.white : AppColors.green2,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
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
          .showSnackBar(const SnackBar(content: Text('请填写房产名称')));
      return;
    }

    setState(() => _saving = true);
    final db = ref.read(databaseProvider);
    final address = _address.text.trim();
    try {
      if (widget.property == null) {
        await db.addProperty(
          name: name,
          address: address.isEmpty ? null : address,
          roleLabel: _role,
        );
      } else {
        await db.updateProperty(
          id: widget.property!.id,
          name: name,
          address: address.isEmpty ? null : address,
          roleLabel: _role,
        );
      }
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
