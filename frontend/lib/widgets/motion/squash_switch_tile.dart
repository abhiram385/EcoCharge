import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import 'motion.dart';

/// A settings row with a switch whose thumb stretches as it travels and settles
/// back into a circle. The whole row is the tap target.
class SquashSwitchTile extends StatefulWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final Widget title;
  final Widget? subtitle;
  const SquashSwitchTile({super.key, required this.value, required this.onChanged, required this.title, this.subtitle});

  @override
  State<SquashSwitchTile> createState() => _SquashSwitchTileState();
}

class _SquashSwitchTileState extends State<SquashSwitchTile> with SingleTickerProviderStateMixin {
  late final AnimationController _position =
      AnimationController(vsync: this, value: widget.value ? 1 : 0);

  @override
  void didUpdateWidget(covariant SquashSwitchTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _position.animateTo(widget.value ? 1 : 0, duration: motionDuration(context, 260), curve: Curves.easeInOut);
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        toggled: widget.value,
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          title: widget.title,
          subtitle: widget.subtitle,
          onTap: () => widget.onChanged(!widget.value),
          trailing: AnimatedBuilder(
            animation: _position,
            builder: (context, _) {
              final t = _position.value;
              final stretch = math.sin(t * math.pi); // 0 at either end, 1 midway
              final width = 22 + 10 * stretch;
              final height = 22 - 6 * stretch;
              return Container(
                width: 52,
                height: 30,
                decoration: BoxDecoration(
                  color: Color.lerp(const Color(0xFFB7CBD4), AppColors.leafGreen, t),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      left: 4 + t * (52 - 8 - width),
                      top: (30 - height) / 2,
                      child: Container(
                        key: const ValueKey('switch-thumb'),
                        width: width,
                        height: height,
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
