/// Shared pieces of the partner screens: page frame, loader, form sheet and the
/// step-up (fresh one-time code) prompt.
library;

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/aero/aero_background.dart';
import '../../widgets/aero/glass_panel.dart';
import '../partner_api.dart';
import '../partner_provider.dart';

String money(dynamic value) => '₹${((value ?? 0) as num).toStringAsFixed(2)}';

String when(dynamic iso) =>
    iso == null ? '—' : DateFormat('d MMM, h:mm a').format(DateTime.parse(iso as String).toLocal());

/// Route guard: the screen is only built for someone whose role allows [action].
class PartnerGuard extends StatelessWidget {
  final String? action;
  final bool adminOnly;
  final WidgetBuilder builder;

  const PartnerGuard({super.key, this.action, this.adminOnly = false, required this.builder});

  @override
  Widget build(BuildContext context) {
    final partner = context.watch<PartnerProvider>();
    final allowed = adminOnly ? partner.isAdmin : (action == null || partner.can(action!));
    if (allowed) return builder(context);
    return const PartnerPage(
      title: 'Partner',
      child: Center(child: Padding(padding: EdgeInsets.all(32), child: Text("You don't have access to this."))),
    );
  }
}

Future<void> openPartner(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

class PartnerPage extends StatelessWidget {
  final String title;
  final Widget child;
  final List<Widget>? actions;
  final Widget? fab;

  const PartnerPage({super.key, required this.title, required this.child, this.actions, this.fab});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title), actions: actions),
        floatingActionButton: fab,
        body: AeroBackground(
          bubbleCount: 3,
          // Kept readable on a wide browser window.
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: child),
          ),
        ),
      );
}

/// Loads data, shows it, and reloads on pull or every [pollEvery].
class PartnerList<T> extends StatefulWidget {
  final Future<T> Function() load;
  final List<Widget> Function(BuildContext context, T data, Future<void> Function() reload) children;
  final Duration? pollEvery;

  const PartnerList({super.key, required this.load, required this.children, this.pollEvery});

  @override
  State<PartnerList<T>> createState() => _PartnerListState<T>();
}

class _PartnerListState<T> extends State<PartnerList<T>> {
  T? _data;
  String? _error;
  Timer? _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
    if (widget.pollEvery != null) {
      _timer = Timer.periodic(widget.pollEvery!, (_) => _reload());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    if (_busy) return; // a slow answer mustn't stack up requests
    _busy = true;
    try {
      final data = await widget.load();
      if (mounted) {
        setState(() {
          _data = data;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          // Access taken away: don't keep showing what was there.
          if (e is ApiException && (e.statusCode == 404 || e.statusCode == 403)) _data = null;
        });
      }
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null) {
      if (_error == null) return const Center(child: CircularProgressIndicator(color: AppColors.skyBlue));
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_error!, textAlign: TextAlign.center),
            TextButton(onPressed: _reload, child: const Text('Try again')),
          ]),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 90),
        children: [
          if (_error != null) Note('Showing the last answer: $_error'),
          ...widget.children(context, data, _reload),
        ],
      ),
    );
  }
}

class Panel extends StatelessWidget {
  final List<Widget> children;
  final VoidCallback? onTap;

  const Panel({super.key, required this.children, this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: GlassPanel(
            radius: 20,
            padding: const EdgeInsets.all(16),
            // Its own surface, so taps on rows inside still ripple.
            child: Material(
              type: MaterialType.transparency,
              child: SizedBox(
                width: double.infinity,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
              ),
            ),
          ),
        ),
      );
}

class Heading extends StatelessWidget {
  final String text;
  const Heading(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(text,
            style: GoogleFonts.baloo2(fontWeight: FontWeight.w700, fontSize: 16, color: AppColors.deepAzure)),
      );
}

class Note extends StatelessWidget {
  final String text;
  final Color color;
  const Note(this.text, {super.key, this.color = AppColors.textSecondary});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Text(text, style: GoogleFonts.nunitoSans(color: color, fontWeight: FontWeight.w600, fontSize: 13)),
      );
}

// ---------- Actions ----------

void say(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

/// Runs a change, reporting failures. If the server wants a fresh one-time code
/// first, asks for it and tries again. Returns null when nothing was done.
Future<dynamic> runPartnerAction(BuildContext context, Future<dynamic> Function() action, {String? done}) async {
  for (var attempt = 0; attempt < 2; attempt++) {
    try {
      final result = await action();
      if (context.mounted && done != null) say(context, done);
      return result ?? true;
    } on ApiException catch (e) {
      if (!context.mounted) return null;
      if (e.body['code'] == 'step_up_required' && attempt == 0) {
        if (!await _stepUp(context) || !context.mounted) return null;
        continue;
      }
      say(context, e.message);
      return null;
    } catch (e) {
      if (context.mounted) say(context, '$e');
      return null;
    }
  }
  return null;
}

Future<bool> _stepUp(BuildContext context) async {
  final api = PartnerApi();
  try {
    final devCode = await api.requestStepUp();
    if (!context.mounted) return false;
    final values = await showForm(context, 'Confirm it\'s you', [
      Field('code', 'Code sent to your phone', type: FieldType.number, initial: devCode),
    ]);
    if (values == null) return false;
    await api.confirmStepUp('${values['code']}');
    return true;
  } on ApiException catch (e) {
    if (context.mounted) say(context, e.message);
    return false;
  }
}

Future<bool> confirmDialog(BuildContext context, String title, String message, {String yes = 'Yes'}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
        ],
      ),
    ) ==
    true;

// ---------- Forms ----------

enum FieldType { text, number, choice, many, dateTime, toggle }

class Field {
  final String key;
  final String label;
  final FieldType type;
  final Object? initial;
  final bool optional;

  /// value -> label, for [FieldType.choice] and [FieldType.many].
  final Map<String, String> options;

  const Field(this.key, this.label,
      {this.type = FieldType.text, this.initial, this.optional = false, this.options = const {}});
}

/// A bottom sheet of fields. Returns the values, or null if dismissed.
/// Numbers come back as num, dates as ISO strings, "many" as a list.
Future<Map<String, dynamic>?> showForm(BuildContext context, String title, List<Field> fields) =>
    showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.chromeMist,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => _FormSheet(title: title, fields: fields),
    );

class _FormSheet extends StatefulWidget {
  final String title;
  final List<Field> fields;
  const _FormSheet({required this.title, required this.fields});

  @override
  State<_FormSheet> createState() => _FormSheetState();
}

class _FormSheetState extends State<_FormSheet> {
  late final Map<String, TextEditingController> _text = {
    for (final f in widget.fields)
      if (f.type == FieldType.text || f.type == FieldType.number)
        f.key: TextEditingController(text: f.initial?.toString() ?? ''),
  };
  late final Map<String, dynamic> _other = {
    for (final f in widget.fields)
      if (f.type == FieldType.choice) f.key: f.initial ?? (f.optional ? null : f.options.keys.firstOrNull),
    for (final f in widget.fields)
      if (f.type == FieldType.many) f.key: <String>{...?(f.initial as Iterable<String>?)},
    for (final f in widget.fields)
      if (f.type == FieldType.toggle) f.key: f.initial == true,
    for (final f in widget.fields)
      if (f.type == FieldType.dateTime) f.key: f.initial as DateTime?,
  };
  String? _problem;

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final values = <String, dynamic>{};
    for (final f in widget.fields) {
      final dynamic value = switch (f.type) {
        FieldType.text => _text[f.key]!.text.trim(),
        FieldType.number => num.tryParse(_text[f.key]!.text.trim()),
        FieldType.many => (_other[f.key] as Set<String>).toList(),
        FieldType.dateTime => (_other[f.key] as DateTime?)?.toUtc().toIso8601String(),
        _ => _other[f.key],
      };
      final missing = value == null || value == '';
      if (missing && !f.optional) {
        setState(() => _problem = 'Fill in "${f.label}"');
        return;
      }
      if (!missing) values[f.key] = value;
    }
    Navigator.pop(context, values);
  }

  Future<void> _pick(String key) async {
    final now = DateTime.now();
    final date = await showDatePicker(
        context: context, initialDate: now, firstDate: now, lastDate: now.add(const Duration(days: 365)));
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(now));
    if (time == null || !mounted) return;
    setState(() => _other[key] = DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }

  Widget _field(Field f) {
    switch (f.type) {
      case FieldType.text:
      case FieldType.number:
        return TextField(
          controller: _text[f.key],
          keyboardType: f.type == FieldType.number
              ? const TextInputType.numberWithOptions(decimal: true, signed: true)
              : TextInputType.text,
          decoration: InputDecoration(labelText: f.label),
        );
      case FieldType.choice:
        return DropdownButtonFormField<String>(
          initialValue: _other[f.key] as String?,
          isExpanded: true,
          decoration: InputDecoration(labelText: f.label),
          items: [
            for (final o in f.options.entries) DropdownMenuItem(value: o.key, child: Text(o.value)),
          ],
          onChanged: (v) => setState(() => _other[f.key] = v),
        );
      case FieldType.many:
        final chosen = _other[f.key] as Set<String>;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Note(f.label),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final o in f.options.entries)
              FilterChip(
                label: Text(o.value),
                selected: chosen.contains(o.key),
                onSelected: (on) => setState(() => on ? chosen.add(o.key) : chosen.remove(o.key)),
              ),
          ]),
        ]);
      case FieldType.toggle:
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(f.label),
          value: _other[f.key] as bool,
          onChanged: (v) => setState(() => _other[f.key] = v),
        );
      case FieldType.dateTime:
        final at = _other[f.key] as DateTime?;
        return ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(f.label),
          subtitle: Text(at == null ? 'Not set' : DateFormat('d MMM yyyy, h:mm a').format(at)),
          trailing: const Icon(Icons.event_rounded),
          onTap: () => _pick(f.key),
        );
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(24, 20, 24, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Heading(widget.title),
            for (final f in widget.fields) Padding(padding: const EdgeInsets.only(top: 10), child: _field(f)),
            if (_problem != null) Note(_problem!, color: AppColors.error),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: _submit, child: const Text('Save')),
          ]),
        ),
      );
}
