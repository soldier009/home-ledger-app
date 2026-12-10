import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

@DataClassName('PropertyRow')
class Properties extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get address => text().nullable()();
  TextColumn get roleLabel => text().withDefault(const Constant('自住'))();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();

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
}

@DataClassName('PaymentRow')
class Payments extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get accountId => text().references(Accounts, #id)();
  TextColumn get type => text()();
  DateTimeColumn get date => dateTime()();
  RealColumn get amount => real()();
  TextColumn get note => text().nullable()();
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
}

@DataClassName('AllocationRow')
class PaymentAllocations extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get paymentId => integer().references(Payments, #id)();
  IntColumn get billId => integer().references(Bills, #id)();
  RealColumn get amount => real()();
}

@DataClassName('ReadingRow')
class Readings extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get accountId => text().references(Accounts, #id)();
  TextColumn get propertyId => text().references(Properties, #id)();
  DateTimeColumn get date => dateTime()();
  RealColumn get cumulative => real()();
  TextColumn get note => text().nullable()();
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

class LedgerData {
  const LedgerData({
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
  int get schemaVersion => 1;

  Future<LedgerData> loadAll() async {
    final propertyRows = await select(properties).get();
    final accountRows = await select(accounts).get();
    final snapshotRows = await (select(balanceSnapshots)
          ..orderBy([(t) => OrderingTerm(expression: t.date)]))
        .get();
    final paymentRows = await (select(payments)
          ..orderBy([(t) => OrderingTerm(expression: t.date)]))
        .get();
    final billRows = await (select(bills)
          ..orderBy([(t) => OrderingTerm(expression: t.dueDate)]))
        .get();
    final allocationRows = await select(paymentAllocations).get();
    final readingRows = await (select(readings)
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
      ),
    );
  }

  Future<void> setPropertyArchived(String id, bool archived) {
    return (update(properties)..where((row) => row.id.equals(id))).write(
      PropertiesCompanion(archived: Value(archived)),
    );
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
      ),
    );
  }

  // ------------------------------------------------------------ 修改与删除

  Future<void> updateSnapshot({
    required int id,
    required DateTime date,
    required double balance,
    String? note,
  }) {
    return (update(balanceSnapshots)..where((row) => row.id.equals(id))).write(
      BalanceSnapshotsCompanion(
        date: Value(date),
        balance: Value(balance),
        note: Value(note),
      ),
    );
  }

  Future<void> deleteSnapshot(int id) {
    return (delete(balanceSnapshots)..where((row) => row.id.equals(id))).go();
  }

  Future<void> updatePayment({
    required int id,
    required DateTime date,
    required double amount,
    String? note,
  }) {
    return (update(payments)..where((row) => row.id.equals(id))).write(
      PaymentsCompanion(
        date: Value(date),
        amount: Value(amount),
        note: Value(note),
      ),
    );
  }

  /// 删除付款：账单分摊一并删除，避免留下孤儿记录。
  Future<void> deletePayment(int id) async {
    await transaction(() async {
      await (delete(paymentAllocations)
            ..where((row) => row.paymentId.equals(id)))
          .go();
      await (delete(payments)..where((row) => row.id.equals(id))).go();
    });
  }

  Future<void> updateBill({
    required int id,
    required String title,
    required DateTime periodStart,
    required DateTime periodEnd,
    required double amountDue,
    required DateTime dueDate,
  }) {
    return (update(bills)..where((row) => row.id.equals(id))).write(
      BillsCompanion(
        title: Value(title),
        periodStart: Value(periodStart),
        periodEnd: Value(periodEnd),
        amountDue: Value(amountDue),
        dueDate: Value(dueDate),
      ),
    );
  }

  /// 删除账单：先清掉指向它的分摊，付款记录保留（钱确实付了）。
  Future<void> deleteBill(int id) async {
    await transaction(() async {
      await (delete(paymentAllocations)..where((row) => row.billId.equals(id)))
          .go();
      await (delete(bills)..where((row) => row.id.equals(id))).go();
    });
  }

  Future<int> addReading({
    required String accountId,
    required String propertyId,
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

  Future<int> addBill({
    required String accountId,
    required String title,
    required DateTime periodStart,
    required DateTime periodEnd,
    required double amountDue,
    required DateTime dueDate,
  }) {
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
