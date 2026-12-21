import 'dart:io';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../partner/screens/live_screen.dart' show bookingCodePrefix;
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../theme/app_theme.dart';
import '../../models/models.dart';
import '../../services/api_service.dart';
import '../../widgets/aero/aero_background.dart';
import '../../widgets/aero/glass_panel.dart';
import '../../widgets/reload_on_reconnect.dart';
import '../../widgets/motion/skeleton.dart';

class HistoryScreen extends StatefulWidget {
  final bool isActive;
  const HistoryScreen({super.key, this.isActive = true});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> with SingleTickerProviderStateMixin, ReloadOnReconnect {
  @override
  void onReconnect() => _load();

  final _api = ApiService();
  late TabController _tabController;

  List<ChargingSession> _sessions = [];
  List<Booking> _bookings = [];
  bool _loading = true;
  String? _sessionsError;
  String? _bookingsError;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _load();
  }

  @override
  void didUpdateWidget(covariant HistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive) {
      _load();
    }
  }

  /// The two lists load separately, so a problem with one still shows the other.
  Future<void> _load() async {
    setState(() => _loading = true);
    Future<String?> attempt(Future<void> Function() load) async {
      try {
        await load();
        return null;
      } catch (e) {
        debugPrint('History: $e');
        return '$e';
      }
    }

    final errors = await Future.wait([
      attempt(() async {
        final raw = await _api.getSessionHistory();
        _sessions = raw.map((s) => ChargingSession.fromJson(s)).toList();
      }),
      attempt(() async {
        final raw = await _api.getBookings();
        _bookings = raw.map((b) => Booking.fromJson(b)).toList();
      }),
    ]);
    if (!mounted) return;
    setState(() {
      _sessionsError = errors[0];
      _bookingsError = errors[1];
      _loading = false;
    });
  }

  Future<void> _export() async {
    setState(() => _exporting = true);
    try {
      final bytes = await _api.exportHistory();
      final dir = await getTemporaryDirectory();
      final filename = 'ecocharge-history-${DateFormat('yyyy-MM-dd').format(DateTime.now())}.csv';
      final file = File('${dir.path}/$filename');
      await file.writeAsBytes(bytes);
      await Share.shareXFiles([XFile(file.path)], subject: 'EcoCharge payment & charging history');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is OfflineException ? e.message : "Couldn't export history. Please try again.")),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('History'),
        actions: [
          IconButton(
            icon: _exporting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.skyBlue),
                  )
                : const Icon(Icons.ios_share_rounded),
            tooltip: 'Export history',
            onPressed: _exporting ? null : _export,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.deepAzure,
          unselectedLabelColor: AppColors.textMuted,
          indicatorColor: AppColors.skyBlue,
          labelStyle: GoogleFonts.nunitoSans(fontWeight: FontWeight.w700),
          tabs: const [Tab(text: 'Charging sessions'), Tab(text: 'Bookings')],
        ),
      ),
      body: AeroBackground(
        bubbleCount: 3,
        child: RefreshIndicator(
          onRefresh: _load,
          child: SkeletonHandoff(
            loading: _loading && _sessions.isEmpty && _bookings.isEmpty,
            skeleton: const SkeletonList(),
            child: TabBarView(
              controller: _tabController,
              children: [
                _sessionsError != null && _sessions.isEmpty
                    ? _errorState('your charging sessions', _sessionsError!)
                    : _sessionsList(),
                _bookingsError != null && _bookings.isEmpty
                    ? _errorState('your bookings', _bookingsError!)
                    : _bookingsList(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _errorState(String what, String detail) {
    return ListView(
      children: [
        const SizedBox(height: 80),
        const Icon(Icons.cloud_off_rounded, size: 48, color: AppColors.textMuted),
        const SizedBox(height: 12),
        Center(
          child: Text("Couldn't load $what", style: GoogleFonts.nunitoSans(color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 8, 32, 0),
          child: Text(detail, textAlign: TextAlign.center, style: GoogleFonts.nunitoSans(color: AppColors.textMuted, fontSize: 12)),
        ),
        const SizedBox(height: 12),
        Center(
          child: TextButton(onPressed: _load, child: const Text('Try again')),
        ),
      ],
    );
  }

  Widget _sessionsList() {
    if (_sessions.isEmpty) {
      return _empty('No charging sessions yet', Icons.bolt_rounded);
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _sessions.length,
      itemBuilder: (context, i) {
        final s = _sessions[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: GlassPanel(
            padding: const EdgeInsets.all(16),
            radius: 20,
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(gradient: AppColors.orbGradient, borderRadius: BorderRadius.circular(14)),
                  child: const Icon(Icons.bolt_rounded, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.stationName, style: GoogleFonts.nunitoSans(fontWeight: FontWeight.w700)),
                      Text(DateFormat('MMM d, h:mm a').format(s.startedAt),
                          style: GoogleFonts.nunitoSans(color: AppColors.textSecondary, fontSize: 12.5)),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('₹${s.cost.toStringAsFixed(0)}', style: GoogleFonts.baloo2(fontWeight: FontWeight.w800, color: AppColors.deepAzure)),
                    Text('${s.energyKwh.toStringAsFixed(1)} kWh', style: GoogleFonts.nunitoSans(color: AppColors.textSecondary, fontSize: 12.5)),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _bookingsList() {
    if (_bookings.isEmpty) {
      return _empty('No bookings yet', Icons.event_available_rounded);
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _bookings.length,
      itemBuilder: (context, i) {
        final b = _bookings[i];
        final statusColor = b.status == 'confirmed'
            ? AppColors.statusAvailable
            : b.status == 'cancelled'
                ? AppColors.error
                : AppColors.textMuted;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: GlassPanel(
            padding: EdgeInsets.zero,
            radius: 20,
            child: ListTile(
              contentPadding: const EdgeInsets.all(16),
              leading: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(gradient: AppColors.orbGradientGreen, borderRadius: BorderRadius.circular(14)),
                child: const Icon(Icons.event_available_rounded, color: Colors.white),
              ),
              title: Text(b.stationName, style: GoogleFonts.nunitoSans(fontWeight: FontWeight.w700)),
              // Tapping a live booking shows the code the station scans.
              onTap: b.status == 'confirmed' ? () => _showCheckInCode(b) : null,
              subtitle: Text(
                '${DateFormat('MMM d, h:mm a').format(b.slotStart)} – ${DateFormat('h:mm a').format(b.slotEnd)}'
                '${b.status != 'confirmed' ? '' : b.checkedInAt != null ? '\nChecked in' : '\nTap for your check-in code'}'
                '${b.holdAmount > 0 ? ' · ₹${b.holdAmount.toStringAsFixed(0)} held' : ''}',
                style: GoogleFonts.nunitoSans(fontSize: 12.5),
              ),
              trailing: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
                child: Text(b.status, style: GoogleFonts.nunitoSans(color: statusColor, fontWeight: FontWeight.w700, fontSize: 11)),
              ),
            ),
          ),
        );
      },
    );
  }

  void _showCheckInCode(Booking b) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(b.stationName),
          content: SizedBox(
            width: 240,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                color: Colors.white,
                child: QrImageView(data: '$bookingCodePrefix${b.id}', size: 220),
              ),
              const SizedBox(height: 8),
              const Text('Show this at the station within 15 minutes of your slot.', textAlign: TextAlign.center),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
        ),
      );

  Widget _empty(String message, IconData icon) {
    return ListView(
      children: [
        const SizedBox(height: 80),
        Icon(icon, size: 48, color: AppColors.textMuted),
        const SizedBox(height: 12),
        Center(child: Text(message, style: GoogleFonts.nunitoSans(color: AppColors.textSecondary, fontWeight: FontWeight.w600))),
      ],
    );
  }
}
