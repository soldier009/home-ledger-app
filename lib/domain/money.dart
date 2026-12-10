import 'package:intl/intl.dart';

final NumberFormat _money = NumberFormat('#,##0.00');
final NumberFormat _moneyZero = NumberFormat('#,##0');

String yuan(double value) => '¥${_money.format(value)}';

String yuanZero(double value) => '¥${_moneyZero.format(value)}';

String mmdd(DateTime date) =>
    '${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';

String monthDayCn(DateTime date) => '${date.month}月${date.day}日';

String weekdayCn(DateTime date) =>
    const ['周一', '周二', '周三', '周四', '周五', '周六', '周日'][date.weekday - 1];

String monthLabelCn(DateTime date) => '${date.year}年${date.month}月';

String monthShortCn(DateTime date) => '${date.month}月';
