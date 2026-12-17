import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';
import '../../theme/app_theme.dart';
import 'motion.dart';

/// A shimmering block standing in for content that is still loading.
class SkeletonBox extends StatelessWidget {
  final double height;
  final double? width;
  final double radius;
  const SkeletonBox({super.key, required this.height, this.width, this.radius = 20});

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: AppColors.surfaceMuted,
      highlightColor: Colors.white,
      enabled: !MediaQuery.of(context).disableAnimations,
      child: Container(
        height: height,
        width: width,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(radius)),
      ),
    );
  }
}

class SkeletonList extends StatelessWidget {
  final double itemHeight;
  const SkeletonList({super.key, this.itemHeight = 80});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (var i = 0; i < 4; i++)
          Padding(padding: const EdgeInsets.only(bottom: 12), child: SkeletonBox(height: itemHeight)),
      ],
    );
  }
}

/// Cross-fades from the skeleton to the real content instead of snapping.
/// [loading] should be true only while there is nothing to show yet, so a
/// refresh keeps the current content on screen.
class SkeletonHandoff extends StatelessWidget {
  final bool loading;
  final Widget skeleton;
  final Widget child;
  const SkeletonHandoff({super.key, required this.loading, required this.skeleton, required this.child});

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: motionDuration(context, 350),
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.passthrough,
        alignment: Alignment.topCenter,
        children: [...previous, if (current != null) current],
      ),
      child: KeyedSubtree(key: ValueKey(loading), child: loading ? skeleton : child),
    );
  }
}
