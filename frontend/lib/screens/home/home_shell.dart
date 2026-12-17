import 'dart:ui';
import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import 'home_screen.dart';
import '../history/history_screen.dart';
import '../../widgets/motion/pill_nav_bar.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final screens = [
      const HomeScreen(),
      HistoryScreen(isActive: _index == 1),
    ];
    return Scaffold(
      body: IndexedStack(index: _index, children: screens),
      bottomNavigationBar: ClipRRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.glassHighlight,
              border: Border(top: BorderSide(color: AppColors.dewWhite.withValues(alpha: 0.9), width: 1.5)),
              boxShadow: [
                BoxShadow(color: AppColors.skyBlue.withValues(alpha: 0.12), blurRadius: 20, offset: const Offset(0, -6)),
              ],
            ),
            child: PillNavBar(
              currentIndex: _index,
              onTap: (i) => setState(() => _index = i),
              items: const [
                PillNavItem(Icons.map_outlined, Icons.map_rounded, 'Explore'),
                PillNavItem(Icons.history_outlined, Icons.history_rounded, 'History'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
