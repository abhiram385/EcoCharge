import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../theme/app_theme.dart';
import 'motion.dart';

class PillNavItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  const PillNavItem(this.icon, this.activeIcon, this.label);
}

/// Bottom navigation with a pill that slides to the tapped tab.
class PillNavBar extends StatelessWidget {
  final List<PillNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;
  const PillNavBar({super.key, required this.items, required this.currentIndex, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final alignment = items.length == 1 ? 0.0 : -1 + 2 * currentIndex / (items.length - 1);
    return SafeArea(
      top: false,
      child: SizedBox(
        height: 64,
        child: Stack(
          children: [
            AnimatedAlign(
              duration: motionDuration(context, 280),
              curve: Curves.easeOutCubic,
              alignment: Alignment(alignment, 0),
              child: FractionallySizedBox(
                widthFactor: 1 / items.length,
                child: Center(
                  child: Container(
                    key: const ValueKey('nav-pill'),
                    height: 52,
                    width: 76,
                    decoration: BoxDecoration(
                      color: AppColors.skyBlue.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: i == currentIndex,
                      child: InkResponse(
                        onTap: () => onTap(i),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              i == currentIndex ? items[i].activeIcon : items[i].icon,
                              color: i == currentIndex ? AppColors.deepAzure : AppColors.textMuted,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              items[i].label,
                              style: GoogleFonts.nunitoSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: i == currentIndex ? AppColors.deepAzure : AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
