import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../theme/app_theme.dart';
import 'motion.dart';

class OriginMenuItem<T> {
  final T value;
  final IconData icon;
  final String label;
  final bool destructive;
  const OriginMenuItem({required this.value, required this.icon, required this.label, this.destructive = false});
}

/// A round button whose menu grows out of the button itself, so it is obvious
/// where the menu came from and where it goes when dismissed.
class OriginMenuButton<T> extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final List<OriginMenuItem<T>> items;
  final ValueChanged<T> onSelected;

  const OriginMenuButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.items,
    required this.onSelected,
  });

  Future<void> _open(BuildContext context) async {
    final navigator = Navigator.of(context);
    final button = context.findRenderObject()! as RenderBox;
    final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
    final origin = button.localToGlobal(Offset.zero, ancestor: overlay) & button.size;

    final selected = await showGeneralDialog<T>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: true,
      barrierLabel: 'Close menu',
      barrierColor: const Color(0x22000000),
      transitionDuration: motionDuration(context, 220),
      pageBuilder: (menuContext, _, __) => Stack(
        children: [
          Positioned(
            top: origin.bottom + 8,
            right: overlay.size.width - origin.right,
            width: 220,
            child: _MenuTransition(
              animation: ModalRoute.of(menuContext)!.animation!,
              child: Material(
                color: Colors.white,
                elevation: 8,
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final item in items)
                      ListTile(
                        leading: Icon(item.icon, color: item.destructive ? AppColors.error : AppColors.skyBlue),
                        title: Text(
                          item.label,
                          style: GoogleFonts.nunitoSans(
                            fontWeight: FontWeight.w700,
                            color: item.destructive ? AppColors.error : AppColors.deepAzure,
                          ),
                        ),
                        onTap: () => Navigator.of(menuContext).pop(item.value),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      // The menu animates itself; this stops the dialog fading the whole page.
      transitionBuilder: (_, __, ___, child) => child,
    );
    if (selected != null) onSelected(selected);
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 2,
      child: IconButton(
        icon: Icon(icon, color: AppColors.deepAzure),
        tooltip: tooltip,
        onPressed: () => _open(context),
      ),
    );
  }
}

class _MenuTransition extends StatelessWidget {
  final Animation<double> animation;
  final Widget child;
  const _MenuTransition({required this.animation, required this.child});

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
    return FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
      child: ScaleTransition(
        alignment: Alignment.topRight, // the corner that touches the button
        scale: Tween<double>(begin: 0.3, end: 1).animate(curved),
        child: child,
      ),
    );
  }
}
