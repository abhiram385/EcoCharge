import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Where charging should stop by default: the next multiple of 10 above the
/// current level (73 gives 80, 79 gives 80, 80 gives 90).
int defaultChargeTarget(int currentPct) => math.min(100, (currentPct ~/ 10 + 1) * 10);

/// The lowest target that would still add charge.
int lowestChargeTarget(int currentPct) => math.min(100, currentPct + 1);

/// Slider that moves in steps of 5, with -/+ buttons for single percent steps.
class ChargeTargetPicker extends StatelessWidget {
  final int value;
  final int min;
  final ValueChanged<int> onChanged;

  /// Called when a change is finished: the drag ends or a button is tapped.
  final ValueChanged<int>? onChangeEnd;

  const ChargeTargetPicker({super.key, required this.value, required this.min, required this.onChanged, this.onChangeEnd});

  int _snap(double raw) => ((raw / 5).round() * 5).clamp(min, 100);

  void _step(int by) {
    final next = (value + by).clamp(min, 100);
    onChanged(next);
    onChangeEnd?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton.filledTonal(
          tooltip: 'Decrease by 1%',
          icon: const Icon(Icons.remove_rounded),
          onPressed: value > min ? () => _step(-1) : null,
        ),
        Expanded(
          child: Slider(
            value: value.clamp(0, 100).toDouble(),
            min: 0,
            max: 100,
            activeColor: AppColors.skyBlue,
            label: '$value%',
            semanticFormatterCallback: (v) => '${v.round()}%',
            onChanged: (v) => onChanged(_snap(v)),
            onChangeEnd: (v) => onChangeEnd?.call(_snap(v)),
          ),
        ),
        IconButton.filledTonal(
          tooltip: 'Increase by 1%',
          icon: const Icon(Icons.add_rounded),
          onPressed: value < 100 ? () => _step(1) : null,
        ),
      ],
    );
  }
}
