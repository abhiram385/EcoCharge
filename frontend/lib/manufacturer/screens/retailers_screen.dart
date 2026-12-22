import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../theme/app_theme.dart';
import '../../widgets/aero/glass_panel.dart';
import '../models/mfg_models.dart';
import '../providers/manufacturer_provider.dart';
import '../widgets/mfg_state_views.dart';
import '../widgets/mfg_status_badge.dart';
import 'retailer_detail_screen.dart';

class RetailersScreen extends StatefulWidget {
  final ManufacturerProvider provider;
  const RetailersScreen({super.key, required this.provider});

  @override
  State<RetailersScreen> createState() => _RetailersScreenState();
}

class _RetailersScreenState extends State<RetailersScreen> {
  final _searchCtrl = TextEditingController();
  RetailerStatus? _status;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openCreateDialog() async {
    final nameCtrl = TextEditingController();
    final cityCtrl = TextEditingController(text: 'Indore');
    final stateCtrl = TextEditingController(text: 'Madhya Pradesh');
    final contactCtrl = TextEditingController();
    final phoneCtrl = TextEditingController(text: '+91 9820012345');
    final emailCtrl = TextEditingController();
    final allocCtrl = TextEditingController(text: '20');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          'Onboard Retailer',
          style: GoogleFonts.baloo2(fontWeight: FontWeight.w800, color: AppColors.deepAzure),
        ),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Business name')),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextField(controller: cityCtrl, decoration: const InputDecoration(labelText: 'City'))),
                    const SizedBox(width: 10),
                    Expanded(child: TextField(controller: stateCtrl, decoration: const InputDecoration(labelText: 'State'))),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(controller: contactCtrl, decoration: const InputDecoration(labelText: 'Contact person')),
                const SizedBox(height: 10),
                TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'Phone (+91)')),
                const SizedBox(height: 10),
                TextField(controller: emailCtrl, decoration: const InputDecoration(labelText: 'Email')),
                const SizedBox(height: 10),
                TextField(
                  controller: allocCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Initial pack allocation'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty) return;
              Navigator.pop(ctx, true);
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );

    if (ok == true && mounted) {
      await widget.provider.createRetailer(
        name: nameCtrl.text,
        city: cityCtrl.text,
        state: stateCtrl.text,
        contactName: contactCtrl.text.trim().isEmpty ? 'Partner Manager' : contactCtrl.text,
        phone: phoneCtrl.text,
        email: emailCtrl.text.trim().isEmpty ? 'ops@partner.in' : emailCtrl.text,
        packsAllocated: int.tryParse(allocCtrl.text) ?? 20,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Created retailer ${nameCtrl.text.trim()}.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final items = widget.provider.retailers.where((r) {
      if (_status != null && r.status != _status) return false;
      if (q.isNotEmpty) {
        final hay = '${r.name} ${r.city} ${r.state} ${r.contactName}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
    final inr = NumberFormat.compactCurrency(locale: 'en_IN', symbol: '₹', decimalDigits: 1);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: GlassPanel(
            radius: 18,
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          hintText: 'Search retailer, city, contact...',
                          prefixIcon: Icon(Icons.search_rounded),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      onPressed: _openCreateDialog,
                      icon: const Icon(Icons.add_business_rounded, size: 18),
                      label: const Text('Add'),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      FilterChip(
                        label: const Text('All'),
                        selected: _status == null,
                        onSelected: (_) => setState(() => _status = null),
                      ),
                      const SizedBox(width: 8),
                      for (final st in RetailerStatus.values) ...[
                        FilterChip(
                          label: Text(st.label),
                          selected: _status == st,
                          onSelected: (_) => setState(() => _status = _status == st ? null : st),
                        ),
                        const SizedBox(width: 8),
                      ],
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
                  icon: Icons.storefront_rounded,
                  title: 'No retailers found',
                  message: 'Adjust your search or add a new partner.',
                  actionLabel: 'Reset filters',
                  onAction: () => setState(() {
                    _searchCtrl.clear();
                    _status = null;
                  }),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, i) {
                    final r = items[i];
                    return InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => RetailerDetailScreen(
                            retailerId: r.id,
                            provider: widget.provider,
                          ),
                        ),
                      ),
                      child: GlassPanel(
                        radius: 18,
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: AppColors.surfaceMuted,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Icon(Icons.storefront_rounded, color: AppColors.deepAzure),
                            ),
                            const SizedBox(width: 12),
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
                                        r.name,
                                        style: GoogleFonts.baloo2(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.deepAzure,
                                        ),
                                      ),
                                      MfgStatusBadge.retailer(r.status, compact: true),
                                    ],
                                  ),
                                  Text(
                                    '${r.city}, ${r.state} · ${r.contactName} · ★ ${r.avgRating}',
                                    style: GoogleFonts.nunitoSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${r.packsSold}/${r.packsAllocated} sold · ${r.packsActive} active · ${r.openClaims} open claims · ${inr.format(r.revenueInr)}',
                                    style: GoogleFonts.nunitoSans(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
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
