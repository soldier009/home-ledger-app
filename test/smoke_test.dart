import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_ledger_app/data/database.dart';
import 'package:home_ledger_app/data/providers.dart';
import 'package:home_ledger_app/data/seed.dart';
import 'package:home_ledger_app/domain/calc.dart';
import 'package:home_ledger_app/domain/models.dart';
import 'package:home_ledger_app/main.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('overview renders and opens curve', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);
    final data = await db.loadAll();
    final today = DateTime.now();

    final summary = LedgerCalc.monthlySummary(data, 'p1', today);
    final balances = LedgerCalc.balancesByKind(data, null, today);
    final reminders = LedgerCalc.reminders(data, 'p1', today);
    final intervals = LedgerCalc.intervalsFor(data, 'a2', today);

    expect(summary.total, greaterThan(0));
    expect(balances.length, 3);
    expect(reminders, isNotEmpty);
    expect(intervals.last.status, IntervalStatus.ongoing);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const HomeLedgerApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('我的家'), findsOneWidget);
    expect(find.text('账户余额'), findsOneWidget);
    expect(find.text('电费余额'), findsOneWidget);
    expect(find.text('本月用量 · 估算'), findsOneWidget);

    await tester.tap(find.text('电费余额'));
    await tester.pumpAndSettle();
    expect(find.text('余额曲线'), findsOneWidget);
    expect(find.text('计费区间'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pumpAndSettle();
    expect(find.text('我的家'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    expect(find.text('记一笔'), findsWidgets);
    expect(find.text('记余额'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '70');
    await tester.pump();
    await tester.tap(find.text('保存余额快照'));
    await tester.pumpAndSettle();
    expect(find.text('我的家'), findsOneWidget);

    final updated = await db.loadAll();
    expect(
      updated.snapshots.where((snapshot) => snapshot.accountId == 'a1').length,
      6,
    );

    await db.close();
  });

  testWidgets('正式包空数据库首次启动不报错', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final db = AppDatabase.forTesting(NativeDatabase.memory());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const HomeLedgerApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('我的家'), findsOneWidget);

    await db.close();
  });

  testWidgets('no-data balance card opens an empty curve', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedIfEmpty(db);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const HomeLedgerApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('出租房'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('水费余额'));
    await tester.pumpAndSettle();

    expect(find.text('余额曲线'), findsOneWidget);
    expect(find.text('该房产还没有水费账户'), findsOneWidget);

    await db.close();
  });
}
