import 'package:flutter/material.dart';
import '../models/outlet_info.dart';
import '../partner/screens/partner_ui.dart';
import '../services/api_service.dart';

/// Who runs an outlet, how dependable it is, what prices are coming, what riders
/// say, and a way to report a problem.
class OutletExtras extends StatefulWidget {
  /// 'stationId' or 'swapPointId'.
  final String idKey;
  final String id;
  final OutletInfo info;

  const OutletExtras({super.key, required this.idKey, required this.id, required this.info});

  @override
  State<OutletExtras> createState() => _OutletExtrasState();
}

class _OutletExtrasState extends State<OutletExtras> {
  final _api = ApiService();
  List<dynamic>? _reviews;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await _api.getJson('/api/reviews', query: {widget.idKey: widget.id});
      if (mounted) setState(() => _reviews = data['reviews'] as List);
    } catch (_) {
      // Reviews are extra; the page works without them.
    }
  }

  Future<void> _review() async {
    final values = await showForm(context, 'Your review', const [
      Field('stars', 'Stars', type: FieldType.choice, initial: '5', options: {
        '5': '★★★★★',
        '4': '★★★★',
        '3': '★★★',
        '2': '★★',
        '1': '★',
      }),
      Field('body', 'What was it like? (optional)', optional: true),
    ]);
    if (values == null || !mounted) return;
    await runPartnerAction(
        context,
        () => _api.send('POST', '/api/reviews',
            body: {...values, 'stars': int.parse(values['stars'] as String), widget.idKey: widget.id}),
        done: 'Thank you');
    await _load();
  }

  Future<void> _report() async {
    final values = await showForm(context, 'Report a problem', const [
      Field('kind', 'What is wrong', type: FieldType.choice, options: {
        'charger_fault': 'Charger or pack not working',
        'blocked': 'Bay blocked',
        'payment': 'Payment problem',
        'safety': 'Safety concern',
        'other': 'Something else',
      }),
      Field('notes', 'Tell us more'),
    ]);
    if (values == null || !mounted) return;
    await runPartnerAction(context, () => _api.send('POST', '/api/incidents', body: {...values, widget.idKey: widget.id}),
        done: 'Reported. Thank you.');
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Panel(children: [
          if (info.operatorName != null) Note('Run by ${info.operatorName}'),
          Note(info.reliability == null
              ? 'Reliability: not enough use yet'
              : 'Reliability: ${info.reliability} out of 100, over 30 days'),
          if (info.reviewCount > 0) Note('Riders: ${info.reviewStars} ★ from ${info.reviewCount}'),
          const Note('Prices include GST.'),
          for (final change in info.upcomingPrices)
            Note('Price changes to ${money(change['price'])} on ${when(change['effectiveAt'])}'),
        ]),
        Wrap(spacing: 8, children: [
          TextButton.icon(onPressed: _report, icon: const Icon(Icons.flag_outlined), label: const Text('Report a problem')),
          TextButton.icon(onPressed: _review, icon: const Icon(Icons.rate_review_outlined), label: const Text('Review')),
        ]),
        for (final r in (_reviews ?? const []).take(5))
          Panel(children: [
            Heading('${'★' * (r['stars'] as int)}  ${r['name']}'),
            if (r['body'] != null) Note(r['body']),
            if (r['reply'] != null) Note('Reply: ${r['reply']}'),
          ]),
      ]),
    );
  }
}
