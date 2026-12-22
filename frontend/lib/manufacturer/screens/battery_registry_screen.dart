import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../theme/app_theme.dart';
import '../../widgets/aero/glass_panel.dart';
import '../models/mfg_models.dart';
import '../providers/manufacturer_provider.dart';
import '../widgets/mfg_state_views.dart';
import '../widgets/mfg_status_badge.dart';
import 'battery_detail_screen.dart';

class BatteryRegistryScreen extends StatefulWidget {
  final ManufacturerProvider provider;
  const BatteryRegistryScreen({super.key, required this.provider});

  @override
  State<BatteryRegistryScreen> createState() => _BatteryRegistryScreenState();
}

class _BatteryRegistryScreenState extends State<BatteryRegistryScreen> {
  final _searchCtrl = TextEditingController();
  BatteryStatus? _statusFilter;
  BatteryChemistry? _chemFilter;
  String? _batchFilter;
  String _sortBy = 'serial';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<BatteryPack> _filtered() {
    final q = _searchCtrl.text.trim().toLowerCase();
    final list = widget.provider.batteries.where((b) {
      if (_statusFilter != null && b.status != _statusFilter) return false;
      if (_chemFilter != null && b.chemistry != _chemFilter) return false;
      if (_batchFilter != null && b.batchId != _batchFilter) return false;
      if (q.isNotEmpty) {
        final hay = '${b.serial} ${b.batchId} ${b.model} ${b.city} ${b.retailerName} ${b.ownerName ?? ''}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    list.sort((a, b) => switch (_sortBy) {
          'soh_asc' => a.sohPct.compareTo(b.sohPct),
          'soh_desc' => b.sohPct.compareTo(a.sohPct),
          'cycles' => b.chargeCycles.compareTo(a.chargeCycles),
          'temp' => b.maxTempC.compareTo(a.maxTempC),
          _ => a.serial.compareTo(b.serial),
        });
    return list;
  }

  Future<void> _openRegisterDialog() async {
    final serialCtrl = TextEditingController(
      text: 'EC-2026-${(widget.provider.batteries.length + 1001)}',
    );
    final batchCtrl = TextEditingController(text: 'EC-2026-Q4');
    final modelCtrl = TextEditingController(text: 'EcoPack 4.0 Pro');
    final capacityCtrl = TextEditingController(text: '4.0');
    final voltageCtrl = TextEditingController(text: '51.8');
    final priceCtrl = TextEditingController(text: '98000');
    var chemistry = BatteryChemistry.nmc;
    var retailerId = widget.provider.retailers.isNotEmpty ? widget.provider.retailers.first.id : 'RET-001';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text(
            'Register Battery Pack',
            style: GoogleFonts.baloo2(fontWeight: FontWeight.w800, color: AppColors.deepAzure),
          ),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: serialCtrl, decoration: const InputDecoration(labelText: 'Serial number')),
                  const SizedBox(height: 10),
                  TextField(controller: batchCtrl, decoration: const InputDecoration(labelText: 'Batch ID')),
                  const SizedBox(height: 10),
                  TextField(controller: modelCtrl, decoration: const InputDecoration(labelText: 'Model name')),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<BatteryChemistry>(
                    initialValue: chemistry,
                    decoration: const InputDecoration(labelText: 'Chemistry'),
                    items: [
                      for (final c in BatteryChemistry.values)
                        DropdownMenuItem(value: c, child: Text(c.label)),
                    ],
                    onChanged: (v) => setLocal(() => chemistry = v ?? chemistry),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: capacityCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Capacity (kWh)'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: voltageCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Voltage (V)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: priceCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Unit price (INR ₹)'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: retailerId,
                    decoration: const InputDecoration(labelText: 'Assign to retailer'),
                    items: [
                      for (final r in widget.provider.retailers)
                        DropdownMenuItem(value: r.id, child: Text('${r.name} (${r.city})')),
                    ],
                    onChanged: (v) => setLocal(() => retailerId = v ?? retailerId),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Register'),
            ),
          ],
        ),
      ),
    );

    if (ok == true && mounted) {
      await widget.provider.registerBattery(
        serial: serialCtrl.text,
        batchId: batchCtrl.text.trim(),
        model: modelCtrl.text.trim(),
        chemistry: chemistry,
        capacityKwh: double.tryParse(capacityCtrl.text) ?? 4.0,
        nominalVoltage: double.tryParse(voltageCtrl.text) ?? 51.8,
        retailerId: retailerId,
        priceInr: double.tryParse(priceCtrl.text) ?? 96000,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Registered ${serialCtrl.text.toUpperCase()} and logged to audit trail.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _filtered();
    final batches = widget.provider.batteries.map((b) => b.batchId).toSet().toList()..sort();
    final inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: GlassPanel(
            radius: 18,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: 'Search serial, batch, city, retailer...',
                          prefixIcon: const Icon(Icons.search_rounded),
                          isDense: true,
                          suffixIcon: _searchCtrl.text.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(Icons.close_rounded),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() {});
                                  },
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      onPressed: _openRegisterDialog,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Register'),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      DropdownButton<BatteryStatus?>(
                        value: _statusFilter,
                        hint: const Text('Status'),
                        underline: const SizedBox(),
                        items: [
                          const DropdownMenuItem(value: null, child: Text('All statuses')),
                          for (final st in BatteryStatus.values)
                            DropdownMenuItem(value: st, child: Text(st.label)),
                        ],
                        onChanged: (v) => setState(() => _statusFilter = v),
                      ),
                      const SizedBox(width: 12),
                      DropdownButton<BatteryChemistry?>(
                        value: _chemFilter,
                        hint: const Text('Chemistry'),
                        underline: const SizedBox(),
                        items: [
                          const DropdownMenuItem(value: null, child: Text('All chemistries')),
                          for (final c in BatteryChemistry.values)
                            DropdownMenuItem(value: c, child: Text(c.label)),
                        ],
                        onChanged: (v) => setState(() => _chemFilter = v),
                      ),
                      const SizedBox(width: 12),
                      DropdownButton<String?>(
                        value: _batchFilter,
                        hint: const Text('Batch'),
                        underline: const SizedBox(),
                        items: [
                          const DropdownMenuItem(value: null, child: Text('All batches')),
                          for (final b in batches)
                            DropdownMenuItem(value: b, child: Text(b)),
                        ],
                        onChanged: (v) => setState(() => _batchFilter = v),
                      ),
                      const SizedBox(width: 12),
                      DropdownButton<String>(
                        value: _sortBy,
                        underline: const SizedBox(),
                        items: const [
                          DropdownMenuItem(value: 'serial', child: Text('Sort: Serial')),
                          DropdownMenuItem(value: 'soh_asc', child: Text('Sort: SoH (Low→High)')),
                          DropdownMenuItem(value: 'soh_desc', child: Text('Sort: SoH (High→Low)')),
                          DropdownMenuItem(value: 'cycles', child: Text('Sort: Charge Cycles')),
                          DropdownMenuItem(value: 'temp', child: Text('Sort: Max Temp')),
                        ],
                        onChanged: (v) => setState(() => _sortBy = v ?? 'serial'),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '${items.length} shown',
                        style: GoogleFonts.nunitoSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? MfgEmptyView(
                  icon: Icons.battery_unknown_rounded,
                  title: 'No matching packs',
                  message: 'Clear your filters or search term to view the full registry.',
                  actionLabel: 'Clear filters',
                  onAction: () => setState(() {
                    _searchCtrl.clear();
                    _statusFilter = null;
                    _chemFilter = null;
                    _batchFilter = null;
                  }),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final b = items[i];
                    return InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => BatteryDetailScreen(
                            serial: b.serial,
                            provider: widget.provider,
                          ),
                        ),
                      ),
                      child: GlassPanel(
                        radius: 18,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        b.serial,
                                        style: GoogleFonts.baloo2(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.deepAzure,
                                        ),
                                      ),
                                      MfgStatusBadge.battery(b.status, compact: true),
                                      Text(
                                        '${b.chemistry.label} · ${b.capacityKwh} kWh',
                                        style: GoogleFonts.nunitoSans(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${b.batchId} · ${b.retailerName} (${b.city}) · ${inr.format(b.priceInr)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.nunitoSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  'SoH ${b.sohPct}%',
                                  style: GoogleFonts.baloo2(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: b.sohPct >= 80 ? AppColors.leafDark : AppColors.error,
                                  ),
                                ),
                                Text(
                                  'SoC ${b.socPct}% · ${b.chargeCycles} cyc',
                                  style: GoogleFonts.nunitoSans(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
