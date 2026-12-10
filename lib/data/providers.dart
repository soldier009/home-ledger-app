import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'database.dart';

final databaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('AppDatabase 未注入'),
);

final ledgerProvider = FutureProvider<LedgerData>(
  (ref) => ref.watch(databaseProvider).loadAll(),
);

final todayProvider = Provider<DateTime>((ref) => DateTime.now());

class PropertyFilter extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? propertyId) => state = propertyId;
}

final propertyFilterProvider =
    NotifierProvider<PropertyFilter, String?>(PropertyFilter.new);
