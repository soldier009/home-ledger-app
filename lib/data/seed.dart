import 'package:drift/drift.dart';

import 'database.dart';

/// 首次启动时写入一套可交互的样例数据。
/// 日期以“当前月”为基准生成，保证任何时候打开都处在进行中的月份。
Future<void> seedIfEmpty(AppDatabase db) async {
  final existing = await db.select(db.properties).get();
  if (existing.isNotEmpty) return;

  final now = DateTime.now();

  DateTime at(int monthOffset, int day) {
    final base = DateTime(now.year, now.month + monthOffset, 1);
    final lastDay = DateTime(base.year, base.month + 1, 0).day;
    return DateTime(base.year, base.month, day.clamp(1, lastDay));
  }

  DateTime monthEnd(int monthOffset) => at(monthOffset, 31);

  await db.transaction(() async {
    await db.batch((batch) {
      batch.insertAll(db.properties, [
        PropertiesCompanion.insert(
          id: 'p1',
          name: '自住房',
          address: const Value('朝阳区 · 望京'),
          roleLabel: const Value('自住'),
        ),
        PropertiesCompanion.insert(
          id: 'p2',
          name: '老家',
          address: const Value('河北 · 保定'),
          roleLabel: const Value('老家'),
        ),
        PropertiesCompanion.insert(
          id: 'p3',
          name: '出租房',
          address: const Value('海淀区 · 中关村'),
          roleLabel: const Value('出租'),
        ),
      ]);

      batch.insertAll(db.accounts, [
        _account('a1', 'p1', 'electric', '电表', 'prepaid', 50, 1),
        _account('a2', 'p1', 'water', '水表', 'prepaid', 20, 2),
        _account('a3', 'p1', 'gas', '燃气表', 'prepaid', 30, 3),
        _account('a4', 'p1', 'property', '物业费', 'billed', null, 4),
        _account('a5', 'p1', 'heat', '暖气费', 'billed', null, 5),
        _account('a6', 'p2', 'electric', '电表', 'prepaid', 50, 1),
        _account('a7', 'p2', 'water', '水表', 'prepaid', 20, 2),
        _account('a8', 'p2', 'gas', '燃气表', 'prepaid', 30, 3),
        _account('a9', 'p3', 'electric', '电表', 'prepaid', 50, 1),
        _account('a10', 'p3', 'property', '物业费', 'billed', null, 2),
      ]);

      batch.insertAll(db.balanceSnapshots, [
        // 自住房 · 电
        _snap('a1', at(-3, 25), 320),
        _snap('a1', at(-2, 25), 285),
        _snap('a1', at(-1, 25), 250),
        _snap('a1', monthEnd(-1), 190),
        _snap('a1', now, 82),
        // 自住房 · 水
        _snap('a2', at(-3, 25), 120),
        _snap('a2', at(-2, 25), 95),
        _snap('a2', at(-1, 1), 62),
        _snap('a2', monthEnd(-1), 50),
        _snap('a2', now, 38.20),
        // 自住房 · 燃气
        _snap('a3', at(-3, 25), 120),
        _snap('a3', at(-2, 25), 110),
        _snap('a3', at(-1, 25), 90),
        _snap('a3', now, 64.80),
        // 老家
        _snap('a6', at(-3, 25), 380),
        _snap('a6', at(-2, 25), 340),
        _snap('a6', at(-1, 25), 310),
        _snap('a6', now, 280),
        _snap('a7', at(-2, 25), 80),
        _snap('a7', at(-1, 25), 60),
        _snap('a7', now, 55),
        _snap('a8', at(-2, 25), 100),
        _snap('a8', at(-1, 25), 85),
        _snap('a8', now, 78),
        // 出租房
        _snap('a9', at(-2, 25), 220),
        _snap('a9', at(-1, 25), 180),
        _snap('a9', now, 150),
      ]);

      batch.insertAll(db.readings, [
        ReadingsCompanion.insert(
          accountId: 'a1',
          propertyId: 'p1',
          date: at(-2, 25),
          cumulative: 12450,
          note: const Value('上次抄表'),
        ),
      ]);
    });

    // 物业费：按月出账，前两个月已缴清，本月待缴。
    final propertyBills = <int, int>{};
    for (var offset = -2; offset <= 0; offset++) {
      final start = DateTime(now.year, now.month + offset, 1);
      final end = DateTime(now.year, now.month + offset + 1, 0);
      final id = await db.into(db.bills).insert(
            BillsCompanion.insert(
              accountId: 'a4',
              title: '物业费 · ${start.year}年${start.month}月',
              periodStart: start,
              periodEnd: end,
              amountDue: 1380,
              dueDate: DateTime(start.year, start.month, 25),
            ),
          );
      propertyBills[offset] = id;
    }

    for (final offset in [-2, -1]) {
      final start = DateTime(now.year, now.month + offset, 1);
      final paymentId = await db.addPayment(
        accountId: 'a4',
        type: 'bill_payment',
        date: DateTime(start.year, start.month, 5),
        amount: 1380,
        note: '物业费',
      );
      final billId = propertyBills[offset];
      if (billId != null) {
        await db.into(db.paymentAllocations).insert(
              PaymentAllocationsCompanion.insert(
                paymentId: paymentId,
                billId: billId,
                amount: 1380,
              ),
            );
      }
    }

    // 暖气费：整个采暖季一张账单，已部分缴纳。
    final heatStart = now.month >= 11
        ? DateTime(now.year, 11, 1)
        : DateTime(now.year - 1, 11, 1);
    final heatEnd = DateTime(heatStart.year + 1, 3, 31);
    final heatBillId = await db.into(db.bills).insert(
          BillsCompanion.insert(
            accountId: 'a5',
            title: '暖气费 · ${heatStart.year}–${heatStart.year + 1} 采暖季',
            periodStart: heatStart,
            periodEnd: heatEnd,
            amountDue: 4100,
            dueDate: DateTime(heatStart.year, 12, 1),
          ),
        );
    final heatPaymentId = await db.addPayment(
      accountId: 'a5',
      type: 'bill_payment',
      date: heatStart.add(const Duration(days: 19)),
      amount: 1640,
      note: '暖气费首期',
    );
    await db.into(db.paymentAllocations).insert(
          PaymentAllocationsCompanion.insert(
            paymentId: heatPaymentId,
            billId: heatBillId,
            amount: 1640,
          ),
        );
  });
}

AccountsCompanion _account(
  String id,
  String propertyId,
  String kind,
  String name,
  String mode,
  double? threshold,
  int sortOrder,
) {
  return AccountsCompanion.insert(
    id: id,
    propertyId: propertyId,
    kind: kind,
    name: name,
    settlementMode: mode,
    lowBalanceThreshold: Value(threshold),
    sortOrder: Value(sortOrder),
  );
}

BalanceSnapshotsCompanion _snap(String accountId, DateTime date, double balance) {
  return BalanceSnapshotsCompanion.insert(
    accountId: accountId,
    date: date,
    balance: balance,
  );
}
