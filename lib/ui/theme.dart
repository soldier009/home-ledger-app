import 'package:material_ui/material_ui.dart';

import '../domain/models.dart';

class AppColors {
  static const bg = Color(0xFFE9E5DD);
  static const paper = Color(0xFFFBFAF8);
  static const card = Color(0xFFFFFFFF);
  static const ink = Color(0xFF1C1C1E);
  static const sub = Color(0xFF8A8A8E);
  static const line = Color(0xFFECE9E3);
  static const lineSoft = Color(0xFFF3F1EC);

  static const green = Color(0xFF1F4D3D);
  static const greenDark = Color(0xFF173F32);
  static const greenMid = Color(0xFF235A45);
  static const green2 = Color(0xFF2F7D5D);
  static const greenSoft = Color(0xFFE8F2ED);

  static const amber = Color(0xFFB8791F);
  static const amberSoft = Color(0xFFFBF1E2);
  static const blue = Color(0xFF3A7CA5);
  static const blueSoft = Color(0xFFE8F1F7);
  static const orange = Color(0xFFC06A3A);
  static const orangeSoft = Color(0xFFFBECE5);
  static const red = Color(0xFFB5544A);
  static const redSoft = Color(0xFFF8E9E7);
  static const purple = Color(0xFF6F5C9A);
  static const purpleSoft = Color(0xFFEFEAF7);
}

extension UtilityKindUi on UtilityKind {
  String get label => switch (this) {
        UtilityKind.electric => '电',
        UtilityKind.water => '水',
        UtilityKind.gas => '燃气',
        UtilityKind.property => '物业',
        UtilityKind.heat => '暖气',
      };

  String get feeLabel => switch (this) {
        UtilityKind.electric => '电费',
        UtilityKind.water => '水费',
        UtilityKind.gas => '燃气费',
        UtilityKind.property => '物业费',
        UtilityKind.heat => '暖气费',
      };

  String get unit => switch (this) {
        UtilityKind.electric => 'kWh',
        UtilityKind.water => 'm³',
        UtilityKind.gas => 'm³',
        _ => '',
      };

  /// 仅用于概览里的用量估算（真正的电费以官方账单为准）。
  double get tariff => switch (this) {
        UtilityKind.electric => 0.55,
        UtilityKind.water => 3.4,
        UtilityKind.gas => 2.8,
        _ => 0,
      };

  Color get color => switch (this) {
        UtilityKind.electric => AppColors.amber,
        UtilityKind.water => AppColors.blue,
        UtilityKind.gas => AppColors.orange,
        UtilityKind.property => AppColors.purple,
        UtilityKind.heat => AppColors.red,
      };

  Color get softColor => switch (this) {
        UtilityKind.electric => AppColors.amberSoft,
        UtilityKind.water => AppColors.blueSoft,
        UtilityKind.gas => AppColors.orangeSoft,
        UtilityKind.property => AppColors.purpleSoft,
        UtilityKind.heat => AppColors.redSoft,
      };

  IconData get icon => switch (this) {
        UtilityKind.electric => Icons.bolt_rounded,
        UtilityKind.water => Icons.water_drop_rounded,
        UtilityKind.gas => Icons.local_fire_department_rounded,
        UtilityKind.property => Icons.apartment_rounded,
        UtilityKind.heat => Icons.thermostat_rounded,
      };
}

ThemeData buildAppTheme() {
  final colorScheme = ColorScheme.fromSeed(
    seedColor: AppColors.green,
    brightness: Brightness.light,
  ).copyWith(
    primary: AppColors.green,
    surface: AppColors.card,
    onSurface: AppColors.ink,
    surfaceContainerHighest: AppColors.lineSoft,
  );

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: AppColors.paper,
    splashFactory: NoSplash.splashFactory,
  );

  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: AppColors.ink,
      displayColor: AppColors.ink,
    ),
    dividerColor: AppColors.line,
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.green,
      contentTextStyle: TextStyle(color: Colors.white, fontSize: 13),
    ),
  );
}
