import 'dart:math';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

/// 同步用的毫秒时间戳。旧数据为 null 时按 0 处理。
int nowMillis() => DateTime.now().millisecondsSinceEpoch;

/// 保证新的修改时间严格大于旧值，避免同毫秒内改动被当成“没变”。
int _nextStamp(int current) {
  final now = nowMillis();
  return now > current ? now : current + 1;
}

/// 生成带前缀的随机同步 ID，作为自增主键之外的第二身份。
String newSyncId(String prefix) {
  const alphabet = '0123456789abcdefghijklmnopqrstuvwxyz';
  final random = Random.secure();
  final buffer = StringBuffer(prefix);
  for (var i = 0; i < 20; i++) {
    buffer.write(alphabet[random.nextInt(alphabet.length)]);
  }
  return buffer.toString();
}

@DataClassName('PropertyRow')
class Properties extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get address => text().nullable()();
  TextColumn get roleLabel => text().withDefault(const Constant('自住'))();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
  IntColumn get updatedAt => integer().nullable().clientDefault(nowMillis)();
  IntColumn get deletedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('AccountRow')
class Accounts extends Table {
  TextColumn get id => text()();
  TextColumn get propertyId => text().references(Properties, #id)();
  TextColumn get kind => text()();
  TextColumn get name => text()();
  TextColumn get settlementMode => text()();
  RealColumn get lowBalanceThreshold => real().nullable()();
  TextColumn get accountNo => text().nullable()();
  TextColumn get meterNo => text().nullable()();
  TextColumn get parentAccountId => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get updatedAt => integer().nullable().clientDefault(nowMillis)();
  IntColumn get deletedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SnapshotRow')
class BalanceSnapshots extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get accountId => text().references(Accounts, #id)();
  DateTimeColumn get date => dateTime()();
  RealColumn get balance => real()();
  TextColumn get note => text().nullable()();
  TextColumn get uuid => text().nullable().clientDefault(() => newSyncId('snap-'))();
  IntColumn get updatedAt => integer().nullable().clientDefault(nowMillis)();
  IntColumn get deletedAt => integer().nullable()();
}

@DataClassName('PaymentRow')
class Payments extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get accountId => text().references(Accounts, #id)();
  TextColumn get type => text()();
  DateTimeColumn get date => dateTime()();
  RealColumn get amount => real()();
  TextColumn get note => text().nullable()();
  TextColumn get uuid => text().nullable().clientDefault(() => newSyncId('pay-'))();
  IntColumn get updatedAt => integer().nullable().clientDefault(nowMillis)();
  IntColumn get deletedAt => integer().nullable()();
}

@DataClassName('BillRow')
class Bills extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get accountId => text().references(Accounts, #id)();
  TextColumn get title => text()();
  DateTimeColumn get periodStart => dateTime()();
  DateTimeColumn get periodEnd => dateTime()();
  RealColumn get amountDue => real()();
  DateTimeColumn get dueDate => dateTime()();
  TextColumn get uuid => text().nullable().clientDefault(() => newSyncId('bill-'))();
  IntColumn get updatedAt => integer().nullable().clientDefault(nowMillis)();
  IntColumn get deletedAt => integer().nullable()();
}

@DataClassName('AllocationRow')
class PaymentAllocations extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get paymentId => integer().references(Payments, #id)();
  IntColumn get billId => integer().references(Bills, #id)();
  RealColumn get amount => real()();
  TextColumn get uuid => text().nullable().clientDefault(() => newSyncId('alloc-'))();
  IntColumn get updatedAt => integer().nullable().clientDefault(nowMillis)();
  IntColumn get deletedAt => integer().nullable()();
}

@DataClassName('ReadingRow')
class Readings extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get accountId => text().references(Accounts, #id)();
  TextColumn get propertyId => text().references(Properties, #id)();
  DateTimeColumn get date => dateTime()();
  RealColumn get cumulative => real()();
  TextColumn get note => text().nullable()();
  TextColumn get uuid => text().nullable().clientDefault(() => newSyncId('read-'))();
  IntColumn get updatedAt => integer().nullable().clientDefault(nowMillis)();
  IntColumn get deletedAt => integer().nullable()();
}

@DataClassName('AccountEventRow')
class AccountEvents extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get accountId => text().references(Accounts, #id)();
  TextColumn get type => text()();
  DateTimeColumn get date => dateTime()();
  TextColumn get note => text().nullable()();
}

@DataClassName('AlertLogRow')
class AlertLogs extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get accountId => text().references(Accounts, #id)();
  TextColumn get level => text()();
  DateTimeColumn get date => dateTime()();
  TextColumn get message => text()();
}

/// 重复出账：同一账户的新账单账期与已有账单重叠。
class DuplicateBillException implements Exception {
  DuplicateBillException(this.existingTitle, this.start, this.end);

  final String existingTitle;
  final DateTime start;
  final DateTime end;

  String get rangeText =>
      '${start.year}/${start.month}/${start.day}–${end.month}/${end.day}';

  @override
  String toString() => '该账户已有账期重叠的账单「$existingTitle」（$rangeText）';
}

class LedgerData {  const LedgerData({
    required this.properties,
    required this.accounts,
    required this.snapshots,
    required this.payments,
    required this.bills,
    required this.allocations,
    required this.readings,
  });

  final List<PropertyRow> properties;
  final List<AccountRow> accounts;
  final List<SnapshotRow> snapshots;
  final List<PaymentRow> payments;
  final List<BillRow> bills;
  final List<AllocationRow> allocations;
  final List<ReadingRow> readings;

  PropertyRow? propertyOf(AccountRow account) {
    for (final p in properties) {
      if (p.id == account.propertyId) return p;
    }
    return null;
  }

  List<AccountRow> accountsOfProperty(String propertyId) =>
      accounts.where((a) => a.propertyId == propertyId).toList();
}

/// 同步用：包含已软删除的行，用来把删除动作带到其他设备。
class SyncData {
  const SyncData({
    required this.properties,
    required this.accounts,
    required this.snapshots,
    required this.payments,
    required this.bills,
    required this.allocations,
    required this.readings,
  });

  final List<PropertyRow> properties;
  final List<AccountRow> accounts;
  final List<SnapshotRow> snapshots;
  final List<PaymentRow> payments;
  final List<BillRow> bills;
  final List<AllocationRow> allocations;
  final List<ReadingRow> readings;
}

@DriftDatabase(
  tables: [
    Properties,
    Accounts,
    BalanceSnapshots,
    Payments,
    Bills,
    PaymentAllocations,
    Readings,
    AccountEvents,
    AlertLogs,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase()
      : super(
          driftDatabase(
            name: 'home_ledger',
            // 仅 Web 端生效：native 平台会忽略此参数（见 drift_flutter/src/native.dart）
            web: DriftWebOptions(
              sqlite3Wasm: Uri.parse('sqlite3.wasm'),
              driftWorker: Uri.parse('drift_worker.js'),
            ),
          ),
        );

  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.addColumn(properties, properties.updatedAt);
            await m.addColumn(accounts, accounts.updatedAt);
            await m.addColumn(balanceSnapshots, balanceSnapshots.uuid);
            await m.addColumn(balanceSnapshots, balanceSnapshots.updatedAt);
            await m.addColumn(balanceSnapshots, balanceSnapshots.deletedAt);
            await m.addColumn(payments, payments.uuid);
            await m.addColumn(payments, payments.updatedAt);
            await m.addColumn(payments, payments.deletedAt);
            await m.addColumn(bills, bills.uuid);
            await m.addColumn(bills, bills.updatedAt);
            await m.addColumn(bills, bills.deletedAt);
            await m.addColumn(paymentAllocations, paymentAllocations.uuid);
            await m.addColumn(paymentAllocations, paymentAllocations.updatedAt);
            await m.addColumn(paymentAllocations, paymentAllocations.deletedAt);
            await m.addColumn(readings, readings.uuid);
            await m.addColumn(readings, readings.updatedAt);
            await m.addColumn(readings, readings.deletedAt);

            // 旧数据补 uuid 与更新时间，保证接入同步后身份稳定。
            const tables = ['balance_snapshots', 'payments', 'bills', 'readings'];
            for (final table in tables) {
              await customStatement(
                "UPDATE $table SET uuid = 'legacy-' || id WHERE uuid IS NULL",
              );
            }
            await customStatement(
              "UPDATE payment_allocations SET uuid = 'legacy-alloc-' || id "
              'WHERE uuid IS NULL',
            );
            const stamp = "CAST(strftime('%s', 'now') AS INTEGER) * 1000";
            for (final table in [
              'properties',
              'accounts',
              'balance_snapshots',
              'payments',
              'bills',
              'payment_allocations',
              'readings',
            ]) {
              await customStatement(
                'UPDATE $table SET updated_at = $stamp WHERE updated_at IS NULL',
              );
            }
          }
          if (from < 3) {
            await m.addColumn(properties, properties.deletedAt);
            await m.addColumn(accounts, accounts.deletedAt);
          }
        },
      );

  Future<LedgerData> loadAll() async {
    final propertyRows = await (select(properties)
          ..where((t) => t.deletedAt.isNull()))
        .get();
    final accountRows = await (select(accounts)
          ..where((t) => t.deletedAt.isNull()))
        .get();
    final snapshotRows = await (select(balanceSnapshots)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm(expression: t.date)]))
        .get();
    final paymentRows = await (select(payments)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm(expression: t.date)]))
        .get();
    final billRows = await (select(bills)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm(expression: t.dueDate)]))
        .get();
    final allocationRows = await (select(paymentAllocations)
          ..where((t) => t.deletedAt.isNull()))
        .get();
    final readingRows = await (select(readings)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm(expression: t.date)]))
        .get();

    return LedgerData(
      properties: propertyRows,
      accounts: accountRows,
      snapshots: snapshotRows,
      payments: paymentRows,
      bills: billRows,
      allocations: allocationRows,
      readings: readingRows,
    );
  }

  /// 同步用全量数据，含软删除行。
  Future<SyncData> loadSyncData() async {
    return SyncData(
      properties: await select(properties).get(),
      accounts: await select(accounts).get(),
      snapshots: await select(balanceSnapshots).get(),
      payments: await select(payments).get(),
      bills: await select(bills).get(),
      allocations: await select(paymentAllocations).get(),
      readings: await select(readings).get(),
    );
  }

  Future<int> addSnapshot({
    required String accountId,
    required DateTime date,
    required double balance,
    String? note,
  }) {
    return into(balanceSnapshots).insert(
      BalanceSnapshotsCompanion.insert(
        accountId: accountId,
        date: date,
        balance: balance,
        note: Value(note),
      ),
    );
  }

  Future<int> addPayment({
    required String accountId,
    required String type,
    required DateTime date,
    required double amount,
    String? note,
  }) {
    return into(payments).insert(
      PaymentsCompanion.insert(
        accountId: accountId,
        type: type,
        date: date,
        amount: amount,
        note: Value(note),
      ),
    );
  }

  // ------------------------------------------------------------ 房产与账户

  Future<String> addProperty({
    required String name,
    String? address,
    String roleLabel = '自住',
  }) async {
    final id = 'p${DateTime.now().microsecondsSinceEpoch}';
    await into(properties).insert(
      PropertiesCompanion.insert(
        id: id,
        name: name,
        address: Value(address),
        roleLabel: Value(roleLabel),
      ),
    );
    return id;
  }

  Future<void> updateProperty({
    required String id,
    required String name,
    String? address,
    required String roleLabel,
  }) {
    return (update(properties)..where((row) => row.id.equals(id))).write(
      PropertiesCompanion(
        name: Value(name),
        address: Value(address),
        roleLabel: Value(roleLabel),
        updatedAt: Value(nowMillis()),
      ),
    );
  }

  Future<void> setPropertyArchived(String id, bool archived) {
    return (update(properties)..where((row) => row.id.equals(id))).write(
      PropertiesCompanion(
        archived: Value(archived),
        updatedAt: Value(nowMillis()),
      ),
    );
  }

  /// 软删除房产：名下账户与它们的记录一并标记删除，同步后其他设备也会消失。
  Future<void> deleteProperty(String id) async {
    final row = await (select(properties)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (row == null) return;
    await transaction(() async {
      final accountRows = await (select(accounts)
            ..where((t) => t.propertyId.equals(id)))
          .get();
      for (final account in accountRows) {
        await _softDeleteAccount(account.id);
        await _markAccountDeleted(account);
      }
      final readingRows = await (select(readings)
            ..where((t) => t.propertyId.equals(id) & t.deletedAt.isNull()))
          .get();
      for (final reading in readingRows) {
        final stamp = _nextStamp(reading.updatedAt ?? 0);
        await (update(readings)..where((t) => t.id.equals(reading.id))).write(
          ReadingsCompanion(deletedAt: Value(stamp), updatedAt: Value(stamp)),
        );
      }
      final stamp = _nextStamp(row.updatedAt ?? 0);
      await (update(properties)..where((t) => t.id.equals(id))).write(
        PropertiesCompanion(deletedAt: Value(stamp), updatedAt: Value(stamp)),
      );
    });
  }

  /// 软删除账户：余额、充值（含分摊）、账单与抄表一起删除。
  Future<void> deleteAccount(String id) async {
    final row = await (select(accounts)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (row == null) return;
    await transaction(() async {
      await _softDeleteAccount(id);
      await _markAccountDeleted(row);
    });
  }

  Future<void> _markAccountDeleted(AccountRow row) async {
    final stamp = _nextStamp(row.updatedAt ?? 0);
    await (update(accounts)..where((t) => t.id.equals(row.id))).write(
      AccountsCompanion(deletedAt: Value(stamp), updatedAt: Value(stamp)),
    );
  }

  /// 账户下的明细逐条软删除，每条都用各自的新时间戳，保证同步时被判为更新。
  Future<void> _softDeleteAccount(String accountId) async {
    final paymentRows = await (select(payments)
          ..where((t) => t.accountId.equals(accountId) & t.deletedAt.isNull()))
        .get();
    final paymentIds = [for (final row in paymentRows) row.id];
    if (paymentIds.isNotEmpty) {
      final allocationRows = await (select(paymentAllocations)
            ..where(
              (t) => t.paymentId.isIn(paymentIds) & t.deletedAt.isNull(),
            ))
          .get();
      for (final row in allocationRows) {
        final stamp = _nextStamp(row.updatedAt ?? 0);
        await (update(paymentAllocations)..where((t) => t.id.equals(row.id)))
            .write(
          PaymentAllocationsCompanion(
            deletedAt: Value(stamp),
            updatedAt: Value(stamp),
          ),
        );
      }
    }
    for (final row in paymentRows) {
      final stamp = _nextStamp(row.updatedAt ?? 0);
      await (update(payments)..where((t) => t.id.equals(row.id))).write(
        PaymentsCompanion(deletedAt: Value(stamp), updatedAt: Value(stamp)),
      );
    }

    final snapshotRows = await (select(balanceSnapshots)
          ..where((t) => t.accountId.equals(accountId) & t.deletedAt.isNull()))
        .get();
    for (final row in snapshotRows) {
      final stamp = _nextStamp(row.updatedAt ?? 0);
      await (update(balanceSnapshots)..where((t) => t.id.equals(row.id))).write(
        BalanceSnapshotsCompanion(
          deletedAt: Value(stamp),
          updatedAt: Value(stamp),
        ),
      );
    }

    final billRows = await (select(bills)
          ..where((t) => t.accountId.equals(accountId) & t.deletedAt.isNull()))
        .get();
    for (final row in billRows) {
      final stamp = _nextStamp(row.updatedAt ?? 0);
      await (update(bills)..where((t) => t.id.equals(row.id))).write(
        BillsCompanion(deletedAt: Value(stamp), updatedAt: Value(stamp)),
      );
    }

    final readingRows = await (select(readings)
          ..where((t) => t.accountId.equals(accountId) & t.deletedAt.isNull()))
        .get();
    for (final row in readingRows) {
      final stamp = _nextStamp(row.updatedAt ?? 0);
      await (update(readings)..where((t) => t.id.equals(row.id))).write(
        ReadingsCompanion(deletedAt: Value(stamp), updatedAt: Value(stamp)),
      );
    }
  }

  Future<void> updateAccount({
    required String id,
    required String name,
    double? lowBalanceThreshold,
  }) {
    return (update(accounts)..where((row) => row.id.equals(id))).write(
      AccountsCompanion(
        name: Value(name),
        lowBalanceThreshold: Value(lowBalanceThreshold),
        updatedAt: Value(nowMillis()),
      ),
    );
  }

  // ------------------------------------------------------------ 修改与删除

  Future<void> updateSnapshot({
    required int id,
    required DateTime date,
    required double balance,
    String? note,
    String? accountId,
  }) {
    return (update(balanceSnapshots)..where((row) => row.id.equals(id))).write(
      BalanceSnapshotsCompanion(
        date: Value(date),
        balance: Value(balance),
        note: Value(note),
        accountId: accountId == null ? const Value.absent() : Value(accountId),
        updatedAt: Value(nowMillis()),
      ),
    );
  }

  /// 软删除：保留行，让其他设备知道这条记录被删了。
  Future<void> deleteSnapshot(int id) async {
    final row = await (select(balanceSnapshots)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (row == null) return;
    final now = _nextStamp(row.updatedAt ?? 0);
    await (update(balanceSnapshots)..where((t) => t.id.equals(id))).write(
      BalanceSnapshotsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> updatePayment({
    required int id,
    required DateTime date,
    required double amount,
    String? note,
    String? accountId,
  }) async {
    final existing = await (select(payments)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    final moved =
        accountId != null && existing != null && existing.accountId != accountId;
    await (update(payments)..where((row) => row.id.equals(id))).write(
      PaymentsCompanion(
        date: Value(date),
        amount: Value(amount),
        note: Value(note),
        accountId: accountId == null ? const Value.absent() : Value(accountId),
        updatedAt: Value(nowMillis()),
      ),
    );
    if (!moved) return;
    // 换了账户，原先挂在旧账户账单上的分摊要作废，避免账单显示已缴却对不上账。
    final allocations = await (select(paymentAllocations)
          ..where((t) => t.paymentId.equals(id) & t.deletedAt.isNull()))
        .get();
    for (final row in allocations) {
      final stamp = _nextStamp(row.updatedAt ?? 0);
      await (update(paymentAllocations)..where((t) => t.id.equals(row.id)))
          .write(
        PaymentAllocationsCompanion(
          deletedAt: Value(stamp),
          updatedAt: Value(stamp),
        ),
      );
    }
  }

  /// 删除付款：账单分摊一并软删除，避免留下孤儿记录。
  Future<void> deletePayment(int id) async {
    final row = await (select(payments)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (row == null) return;
    final now = _nextStamp(row.updatedAt ?? 0);
    await transaction(() async {
      await (update(paymentAllocations)
            ..where((row) => row.paymentId.equals(id)))
          .write(
            PaymentAllocationsCompanion(
              deletedAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      await (update(payments)..where((row) => row.id.equals(id))).write(
        PaymentsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
        ),
      );
    });
  }

  Future<void> updateBill({
    required int id,
    required String title,
    required DateTime periodStart,
    required DateTime periodEnd,
    required double amountDue,
    required DateTime dueDate,
    String? accountId,
  }) {
    return (update(bills)..where((row) => row.id.equals(id))).write(
      BillsCompanion(
        title: Value(title),
        periodStart: Value(periodStart),
        periodEnd: Value(periodEnd),
        amountDue: Value(amountDue),
        dueDate: Value(dueDate),
        accountId: accountId == null ? const Value.absent() : Value(accountId),
        updatedAt: Value(nowMillis()),
      ),
    );
  }

  /// 删除账单：先软删除指向它的分摊，付款记录保留（钱确实付了）。
  Future<void> deleteBill(int id) async {
    final row = await (select(bills)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (row == null) return;
    final now = _nextStamp(row.updatedAt ?? 0);
    await transaction(() async {
      await (update(paymentAllocations)
            ..where((row) => row.billId.equals(id)))
          .write(
            PaymentAllocationsCompanion(
              deletedAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      await (update(bills)..where((row) => row.id.equals(id))).write(
        BillsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
        ),
      );
    });
  }

  Future<void> updateReading({
    required int id,
    required DateTime date,
    required double cumulative,
    String? note,
    String? accountId,
    String? propertyId,
  }) {
    return (update(readings)..where((row) => row.id.equals(id))).write(
      ReadingsCompanion(
        date: Value(date),
        cumulative: Value(cumulative),
        note: Value(note),
        accountId: accountId == null ? const Value.absent() : Value(accountId),
        propertyId: propertyId == null ? const Value.absent() : Value(propertyId),
        updatedAt: Value(nowMillis()),
      ),
    );
  }

  Future<void> deleteReading(int id) async {
    final row =
        await (select(readings)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return;
    final now = _nextStamp(row.updatedAt ?? 0);
    await (update(readings)..where((t) => t.id.equals(id))).write(
      ReadingsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
      ),
    );
  }

  /// 清空全部数据：余额快照、充值、账单、分摊、抄表，以及房产与账户。
  /// 全部走软删除，同步到其他设备时才会一并清除，不会“复活”。
  Future<int> clearLedgerRecords() async {
    var removed = 0;

    Future<void> clearSnapshots() async {
      final rows = await (select(balanceSnapshots)
            ..where((t) => t.deletedAt.isNull()))
          .get();
      if (rows.isEmpty) return;
      final stamp = _nextStamp(
        rows.fold<int>(0, (max, row) {
          final value = row.updatedAt ?? 0;
          return value > max ? value : max;
        }),
      );
      await (update(balanceSnapshots)..where((t) => t.deletedAt.isNull()))
          .write(
        BalanceSnapshotsCompanion(
          deletedAt: Value(stamp),
          updatedAt: Value(stamp),
        ),
      );
      removed += rows.length;
    }

    Future<void> clearPayments() async {
      final rows =
          await (select(payments)..where((t) => t.deletedAt.isNull())).get();
      if (rows.isEmpty) return;
      final stamp = _nextStamp(
        rows.fold<int>(0, (max, row) {
          final value = row.updatedAt ?? 0;
          return value > max ? value : max;
        }),
      );
      await (update(payments)..where((t) => t.deletedAt.isNull())).write(
        PaymentsCompanion(
          deletedAt: Value(stamp),
          updatedAt: Value(stamp),
        ),
      );
      removed += rows.length;
    }

    Future<void> clearAllocations() async {
      final rows = await (select(paymentAllocations)
            ..where((t) => t.deletedAt.isNull()))
          .get();
      if (rows.isEmpty) return;
      final stamp = _nextStamp(
        rows.fold<int>(0, (max, row) {
          final value = row.updatedAt ?? 0;
          return value > max ? value : max;
        }),
      );
      await (update(paymentAllocations)..where((t) => t.deletedAt.isNull()))
          .write(
        PaymentAllocationsCompanion(
          deletedAt: Value(stamp),
          updatedAt: Value(stamp),
        ),
      );
      removed += rows.length;
    }

    Future<void> clearBills() async {
      final rows =
          await (select(bills)..where((t) => t.deletedAt.isNull())).get();
      if (rows.isEmpty) return;
      final stamp = _nextStamp(
        rows.fold<int>(0, (max, row) {
          final value = row.updatedAt ?? 0;
          return value > max ? value : max;
        }),
      );
      await (update(bills)..where((t) => t.deletedAt.isNull())).write(
        BillsCompanion(
          deletedAt: Value(stamp),
          updatedAt: Value(stamp),
        ),
      );
      removed += rows.length;
    }

    Future<void> clearReadings() async {
      final rows =
          await (select(readings)..where((t) => t.deletedAt.isNull())).get();
      if (rows.isEmpty) return;
      final stamp = _nextStamp(
        rows.fold<int>(0, (max, row) {
          final value = row.updatedAt ?? 0;
          return value > max ? value : max;
        }),
      );
      await (update(readings)..where((t) => t.deletedAt.isNull())).write(
        ReadingsCompanion(
          deletedAt: Value(stamp),
          updatedAt: Value(stamp),
        ),
      );
      removed += rows.length;
    }

    Future<void> clearAccounts() async {
      final rows =
          await (select(accounts)..where((t) => t.deletedAt.isNull())).get();
      if (rows.isEmpty) return;
      final stamp = _nextStamp(
        rows.fold<int>(0, (max, row) {
          final value = row.updatedAt ?? 0;
          return value > max ? value : max;
        }),
      );
      await (update(accounts)..where((t) => t.deletedAt.isNull())).write(
        AccountsCompanion(
          deletedAt: Value(stamp),
          updatedAt: Value(stamp),
        ),
      );
      removed += rows.length;
    }

    Future<void> clearProperties() async {
      final rows =
          await (select(properties)..where((t) => t.deletedAt.isNull())).get();
      if (rows.isEmpty) return;
      final stamp = _nextStamp(
        rows.fold<int>(0, (max, row) {
          final value = row.updatedAt ?? 0;
          return value > max ? value : max;
        }),
      );
      await (update(properties)..where((t) => t.deletedAt.isNull())).write(
        PropertiesCompanion(
          deletedAt: Value(stamp),
          updatedAt: Value(stamp),
        ),
      );
      removed += rows.length;
    }

    await transaction(() async {
      await clearSnapshots();
      await clearPayments();
      await clearBills();
      await clearAllocations();
      await clearReadings();
      await clearAccounts();
      await clearProperties();
    });

    return removed;
  }

  Future<int> addReading({
    required String accountId,    required String propertyId,
    required DateTime date,
    required double cumulative,
    String? note,
  }) {
    return into(readings).insert(
      ReadingsCompanion.insert(
        accountId: accountId,
        propertyId: propertyId,
        date: date,
        cumulative: cumulative,
        note: Value(note),
      ),
    );
  }

  /// 新建账户（房产页 / 账单页补建账户都用它）。
  Future<String> addAccount({
    required String propertyId,
    required String kind,
    required String name,
    String settlementMode = 'billed',
    double? lowBalanceThreshold,
    int sortOrder = 0,
  }) async {
    final id = 'a${DateTime.now().microsecondsSinceEpoch}';
    await into(accounts).insert(
      AccountsCompanion.insert(
        id: id,
        propertyId: propertyId,
        kind: kind,
        name: name,
        settlementMode: settlementMode,
        lowBalanceThreshold: Value(lowBalanceThreshold),
        sortOrder: Value(sortOrder),
      ),
    );
    return id;
  }

  /// 同一账户已有账期与新账单重叠时抛出，用于阻止重复出账。
  Future<int> addBill({
    required String accountId,
    required String title,
    required DateTime periodStart,
    required DateTime periodEnd,
    required double amountDue,
    required DateTime dueDate,
  }) async {
    final start = DateTime(periodStart.year, periodStart.month, periodStart.day);
    final end = DateTime(periodEnd.year, periodEnd.month, periodEnd.day);
    final existing = await (select(bills)
          ..where((row) => row.accountId.equals(accountId))
          ..where((row) => row.deletedAt.isNull()))
        .get();
    for (final bill in existing) {
      final otherStart =
          DateTime(bill.periodStart.year, bill.periodStart.month, bill.periodStart.day);
      final otherEnd =
          DateTime(bill.periodEnd.year, bill.periodEnd.month, bill.periodEnd.day);
      if (!otherEnd.isBefore(start) && !otherStart.isAfter(end)) {
        throw DuplicateBillException(bill.title, otherStart, otherEnd);
      }
    }
    return into(bills).insert(
      BillsCompanion.insert(
        accountId: accountId,
        title: title,
        periodStart: periodStart,
        periodEnd: periodEnd,
        amountDue: amountDue,
        dueDate: dueDate,
      ),
    );
  }

  /// 缴账单：一笔缴费 + 一条账单项分摊，写入同一事务。
  Future<void> addBillPayment({
    required int billId,
    required String accountId,
    required DateTime date,
    required double amount,
    String? note,
  }) async {
    await transaction(() async {
      final paymentId = await into(payments).insert(
        PaymentsCompanion.insert(
          accountId: accountId,
          type: 'bill_payment',
          date: date,
          amount: amount,
          note: Value(note),
        ),
      );
      await into(paymentAllocations).insert(
        PaymentAllocationsCompanion.insert(
          paymentId: paymentId,
          billId: billId,
          amount: amount,
        ),
      );
    });
  }
}
