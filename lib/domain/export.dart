import 'dart:convert';

import '../data/database.dart';

/// 把本地数据导出成 JSON，便于备份或换机时人工搬运。
class LedgerExport {
  const LedgerExport._();

  static String toJson(LedgerData data) {
    return const JsonEncoder.withIndent('  ').convert({
      'format': 'home-ledger-export',
      'version': 1,
      'exported_at': DateTime.now().toIso8601String(),
      'properties': [
        for (final row in data.properties)
          {
            'id': row.id,
            'name': row.name,
            'address': row.address,
            'role': row.roleLabel,
            'archived': row.archived,
          },
      ],
      'accounts': [
        for (final row in data.accounts)
          {
            'id': row.id,
            'property_id': row.propertyId,
            'kind': row.kind,
            'name': row.name,
            'settlement_mode': row.settlementMode,
            'low_balance_threshold': row.lowBalanceThreshold,
            'account_no': row.accountNo,
            'meter_no': row.meterNo,
            'sort_order': row.sortOrder,
          },
      ],
      'snapshots': [
        for (final row in data.snapshots)
          {
            'id': row.id,
            'account_id': row.accountId,
            'date': row.date.toIso8601String(),
            'balance': row.balance,
            'note': row.note,
          },
      ],
      'payments': [
        for (final row in data.payments)
          {
            'id': row.id,
            'account_id': row.accountId,
            'type': row.type,
            'date': row.date.toIso8601String(),
            'amount': row.amount,
            'note': row.note,
          },
      ],
      'bills': [
        for (final row in data.bills)
          {
            'id': row.id,
            'account_id': row.accountId,
            'title': row.title,
            'period_start': row.periodStart.toIso8601String(),
            'period_end': row.periodEnd.toIso8601String(),
            'amount_due': row.amountDue,
            'due_date': row.dueDate.toIso8601String(),
          },
      ],
      'allocations': [
        for (final row in data.allocations)
          {
            'payment_id': row.paymentId,
            'bill_id': row.billId,
            'amount': row.amount,
          },
      ],
    });
  }
}
