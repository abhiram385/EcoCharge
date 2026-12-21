import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'partner_ui.dart';

/// Returns what was scanned, or typed when there is no camera to use.
class ScanScreen extends StatefulWidget {
  final String title;
  const ScanScreen({super.key, required this.title});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  bool _done = false;

  void _finish(String? value) {
    if (_done || value == null || value.trim().isEmpty || !mounted) return;
    _done = true; // the camera reports the same code many times a second
    Navigator.of(context).pop(value.trim());
  }

  Future<void> _type() async {
    final values = await showForm(context, 'Enter the code', const [Field('code', 'Code or serial number')]);
    _finish(values?['code'] as String?);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Column(children: [
          Expanded(
            child: MobileScanner(
              onDetect: (capture) => _finish(capture.barcodes.firstOrNull?.rawValue),
              errorBuilder: (context, error) => const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Text('The camera is not available. Type the code instead.', textAlign: TextAlign.center),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: OutlinedButton.icon(
                onPressed: _type,
                icon: const Icon(Icons.keyboard_rounded),
                label: const Text('Type it instead'),
              ),
            ),
          ),
        ]),
      );
}

Future<String?> scanCode(BuildContext context, String title) =>
    Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => ScanScreen(title: title)));
