import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../utils/reg_number.dart';

/// Number plate entry. The plate is optional, so blank is fine; anything typed
/// has to be a real Indian registration number.
class PlateField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  const PlateField({super.key, required this.controller, this.onChanged, this.autofocus = false});

  static bool isAcceptable(String text) => text.trim().isEmpty || normalizeRegNumber(text) != null;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, value, _) => TextField(
        controller: controller,
        autofocus: autofocus,
        onChanged: onChanged,
        textCapitalization: TextCapitalization.characters,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9 -]')),
          LengthLimitingTextInputFormatter(15),
          TextInputFormatter.withFunction((_, next) => next.copyWith(text: next.text.toUpperCase())),
        ],
        decoration: InputDecoration(
          labelText: 'Number plate (optional)',
          hintText: 'MP 04 AB 1234',
          errorText: isAcceptable(value.text) ? null : regNumberError,
          errorMaxLines: 2,
        ),
      ),
    );
  }
}

/// Asks for a plate. Returns null if cancelled, '' if left blank, otherwise the
/// plate spaced the usual way.
Future<String?> showPlateDialog(BuildContext context, {required String title, String initial = ''}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _PlateDialog(title: title, initial: initial),
  );
}

class _PlateDialog extends StatefulWidget {
  final String title;
  final String initial;
  const _PlateDialog({required this.title, required this.initial});

  @override
  State<_PlateDialog> createState() => _PlateDialogState();
}

class _PlateDialogState extends State<_PlateDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(widget.title),
      content: PlateField(controller: _controller, autofocus: true),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ValueListenableBuilder(
          valueListenable: _controller,
          builder: (context, value, _) => TextButton(
            onPressed: PlateField.isAcceptable(value.text)
                ? () => Navigator.pop(context, normalizeRegNumber(value.text) ?? '')
                : null,
            child: const Text('Save'),
          ),
        ),
      ],
    );
  }
}
