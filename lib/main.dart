import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'data/database.dart';
import 'data/providers.dart';
import 'data/seed.dart';
import 'ui/screens/overview_screen.dart';
import 'ui/screens/profile_screen.dart';
import 'ui/screens/property_screen.dart';
import 'ui/screens/record_screen.dart';
import 'ui/screens/report_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 网页端用浏览器原生 WebCrypto 做 PBKDF2/AES-GCM，比纯 Dart 快一个数量级。
  // 非浏览器平台 isSupported 恒为 false，保持原有实现。
  if (BrowserCryptography.isSupported) {
    Cryptography.instance = BrowserCryptography();
  }
  final database = AppDatabase();
  if (kDebugMode) {
    // 示例数据只在调试时写入；正式包首次启动是空的，不再需要装完再清一遍。
    await seedIfEmpty(database);
  }

  runApp(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(database)],
      child: const HomeLedgerApp(),
    ),
  );
}

class HomeLedgerApp extends StatelessWidget {
  const HomeLedgerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '家账',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const MainShell(),
    );
  }
}

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  int _index = 0;

  static const _screens = [
    OverviewScreen(),
    ReportScreen(),
    PropertyScreen(),
    ProfileScreen(),
  ];

  void _openRecord() {
    // 跟随总览页当前选中的房产：选中哪套房，加号就默认记哪套房
    final propertyId = ref.read(propertyFilterProvider);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RecordScreen(initialPropertyId: propertyId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: IndexedStack(index: _index, children: _screens),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: SizedBox(
          width: 52,
          height: 52,
          child: FloatingActionButton(
            onPressed: _openRecord,
            backgroundColor: AppColors.green,
            foregroundColor: Colors.white,
            elevation: 8,
            shape: const CircleBorder(),
            child: const Icon(Icons.add_rounded, size: 26),
          ),
        ),
      ),
      bottomNavigationBar: _BottomBar(
        index: _index,
        onSelect: (value) => setState(() => _index = value),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.index, required this.onSelect});

  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return Container(
      height: 76 + bottomInset,
      padding: EdgeInsets.only(bottom: bottomInset),
      decoration: const BoxDecoration(
        color: AppColors.card,
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        children: [
          _tab(0, Icons.home_rounded, '总览'),
          _tab(1, Icons.bar_chart_rounded, '报表'),
          const SizedBox(width: 66),
          _tab(2, Icons.apartment_rounded, '房产'),
          _tab(3, Icons.person_rounded, '我的'),
        ],
      ),
    );
  }

  Widget _tab(int value, IconData icon, String label) {
    final selected = index == value;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onSelect(value),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 21,
              color: selected ? AppColors.green : const Color(0xFFA19D96),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 9,
                color: selected ? AppColors.green : const Color(0xFFA19D96),
                fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

