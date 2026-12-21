import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../theme/app_theme.dart';
import '../partner_api.dart';
import '../partner_provider.dart';
import 'money_actions.dart';
import 'partner_ui.dart';

const _reports = {
  'outlet-comparison': 'Compare outlets',
  'usage-heatmap': 'Busy hours',
  'energy': 'Energy delivered',
  'sessions': 'Sessions',
  'no-show-rate': 'No-shows',
  'swaps-per-day': 'Swaps per day',
  'stockout-minutes': 'Out-of-stock time',
};

/// The owner's reports over the last 30 days.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  String _kind = _reports.keys.first;

  @override
  Widget build(BuildContext context) {
    final org = context.watch<PartnerProvider>().current?.orgId;
    final path = '/orgs/$org/reports/$_kind';
    return PartnerPage(
      title: 'Reports',
      actions: [
        IconButton(
          tooltip: 'Download',
          icon: const Icon(Icons.download_rounded),
          onPressed: () => shareCsv(context, path, 'ecocharge-$_kind.csv'),
        ),
      ],
      child: Column(children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Row(children: [
            for (final r in _reports.entries)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(r.value),
                  selected: r.key == _kind,
                  onSelected: (_) => setState(() => _kind = r.key),
                ),
              ),
          ]),
        ),
        Expanded(
          child: PartnerList<Map<String, dynamic>>(
            key: ValueKey(path),
            load: () async => await PartnerApi().get(path) as Map<String, dynamic>,
            children: (context, data, reload) {
              final rows = data['rows'] as List;
              if (rows.isEmpty) return const [Note('Nothing in the last 30 days.')];
              if (data['kind'] == 'usage-heatmap') return _heatmaps(rows);
              final columns = List<String>.from(data['columns']);
              return [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columns: [for (final c in columns) DataColumn(label: Text(c.replaceAll('_', ' ')))],
                    rows: [
                      for (final row in rows)
                        DataRow(cells: [for (final c in columns) DataCell(Text('${row[c] ?? '—'}'))]),
                    ],
                  ),
                ),
              ];
            },
          ),
        ),
      ]),
    );
  }

  /// One grid per connector: a row for each weekday, a square for each hour.
  List<Widget> _heatmaps(List<dynamic> rows) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final byConnector = <String, List<dynamic>>{};
    for (final r in rows) {
      byConnector.putIfAbsent(r['connector_id'] as String, () => []).add(r);
    }
    return [
      const Note('Darker squares are busier. Left to right is midnight to midnight.'),
      for (final list in byConnector.values)
        Panel(children: [
          Heading('${list.first['station']} · ${list.first['connector']}'),
          for (var day = 1; day <= 7; day++)
            Row(children: [
              SizedBox(width: 34, child: Note(days[day - 1])),
              for (var hour = 0; hour < 24; hour++) Expanded(child: _cell(list, day, hour)),
            ]),
        ]),
    ];
  }

  Widget _cell(List<dynamic> list, int day, int hour) {
    num minutes = 0;
    num most = 1;
    for (final r in list) {
      final m = r['minutes'] as num;
      if (m > most) most = m;
      if (r['weekday'] == day && r['hour'] == hour) minutes = m;
    }
    return Tooltip(
      message: '$hour:00 · $minutes minutes',
      child: Container(
        height: 14,
        margin: const EdgeInsets.all(0.5),
        color: AppColors.skyBlue.withValues(alpha: 0.08 + 0.92 * (minutes / most)),
      ),
    );
  }
}
