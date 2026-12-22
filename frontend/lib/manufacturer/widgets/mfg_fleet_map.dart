import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../../theme/app_theme.dart';
import '../../utils/maps_status.dart';
import '../models/mfg_models.dart';

/// Displays battery/retailer locations using Google Maps when available, or a
/// clean India coordinate fallback map when no API key is configured (or on
/// desktop/test environments where the native map view is unavailable).
class MfgFleetMap extends StatefulWidget {
  final List<BatteryPack> batteries;
  final double height;
  final String? title;
  final bool forceFallback;
  final ValueChanged<String>? onCitySelected;

  const MfgFleetMap({
    super.key,
    required this.batteries,
    this.height = 280,
    this.title,
    this.forceFallback = false,
    this.onCitySelected,
  });

  @override
  State<MfgFleetMap> createState() => _MfgFleetMapState();
}

class _MfgFleetMapState extends State<MfgFleetMap> {
  bool _useFallback = true;
  String? _selectedCity;

  @override
  void initState() {
    super.initState();
    _useFallback = widget.forceFallback || !_canUseGoogleMaps();
  }

  bool _canUseGoogleMaps() {
    if (kIsWeb) {
      final status = mapsProblem();
      return status == null;
    }
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  @override
  Widget build(BuildContext context) {
    final cityGroups = <String, List<BatteryPack>>{};
    for (final b in widget.batteries) {
      cityGroups.putIfAbsent(b.city, () => []).add(b);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.title != null || !_useFallback)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                if (widget.title != null)
                  Expanded(
                    child: Text(
                      widget.title!,
                      style: GoogleFonts.baloo2(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.deepAzure,
                      ),
                    ),
                  ),
                if (!_canUseGoogleMaps())
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.sunPale,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.layers_rounded, size: 12, color: Color(0xFF9C5D00)),
                        const SizedBox(width: 4),
                        Text(
                          'Fallback Map View',
                          style: GoogleFonts.nunitoSans(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF9C5D00),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  TextButton.icon(
                    onPressed: () => setState(() => _useFallback = !_useFallback),
                    icon: Icon(_useFallback ? Icons.map_rounded : Icons.grid_on_rounded, size: 16),
                    label: Text(_useFallback ? 'Google Map' : 'Schematic Map'),
                  ),
              ],
            ),
          ),
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            height: widget.height,
            child: _useFallback
                ? _IndiaFallbackMap(
                    cityGroups: cityGroups,
                    selectedCity: _selectedCity,
                    onSelectCity: (city) {
                      setState(() => _selectedCity = city);
                      widget.onCitySelected?.call(city);
                    },
                  )
                : _GoogleFleetMap(batteries: widget.batteries),
          ),
        ),
      ],
    );
  }
}

class _GoogleFleetMap extends StatelessWidget {
  final List<BatteryPack> batteries;
  const _GoogleFleetMap({required this.batteries});

  @override
  Widget build(BuildContext context) {
    final center = batteries.isEmpty
        ? const LatLng(20.5937, 78.9629)
        : LatLng(batteries.first.lat, batteries.first.lng);
    final markers = batteries.take(40).map((b) {
      final hue = b.status == BatteryStatus.faulty || b.status == BatteryStatus.stolen
          ? BitmapDescriptor.hueRed
          : (b.status == BatteryStatus.charging ? BitmapDescriptor.hueOrange : BitmapDescriptor.hueGreen);
      return Marker(
        markerId: MarkerId(b.id),
        position: LatLng(b.lat, b.lng),
        icon: BitmapDescriptor.defaultMarkerWithHue(hue),
        infoWindow: InfoWindow(
          title: b.serial,
          snippet: '${b.status.label} · SoH ${b.sohPct}% · ${b.city}',
        ),
      );
    }).toSet();

    return GoogleMap(
      initialCameraPosition: CameraPosition(
        target: center,
        zoom: batteries.length == 1 ? 13 : 5,
      ),
      markers: markers,
      zoomControlsEnabled: true,
      mapToolbarEnabled: false,
    );
  }
}

class _IndiaFallbackMap extends StatelessWidget {
  final Map<String, List<BatteryPack>> cityGroups;
  final String? selectedCity;
  final ValueChanged<String> onSelectCity;

  const _IndiaFallbackMap({
    required this.cityGroups,
    required this.selectedCity,
    required this.onSelectCity,
  });

  // India geographic bounding box for clean projection.
  static const double _minLat = 7.5;
  static const double _maxLat = 32.5;
  static const double _minLng = 68.0;
  static const double _maxLng = 92.0;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFCDEEFB), Color(0xFFE7F6FB)],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 1.5),
        borderRadius: BorderRadius.circular(18),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          final selectedPacks = selectedCity != null ? cityGroups[selectedCity] : null;

          return Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(painter: _IndiaGridPainter()),
              ),
              for (final entry in cityGroups.entries)
                Builder(builder: (_) {
                  final list = entry.value;
                  final lat = list.fold<double>(0, (s, b) => s + b.lat) / list.length;
                  final lng = list.fold<double>(0, (s, b) => s + b.lng) / list.length;
                  final x = ((lng - _minLng) / (_maxLng - _minLng)).clamp(0.08, 0.92) * w;
                  final y = (1 - (lat - _minLat) / (_maxLat - _minLat)).clamp(0.10, 0.88) * h;
                  final hasIssue = list.any(
                    (b) => b.status == BatteryStatus.faulty || b.status == BatteryStatus.stolen || b.status == BatteryStatus.recalled,
                  );
                  final isSelected = entry.key == selectedCity;
                  final color = hasIssue ? AppColors.error : AppColors.leafDark;
                  return Positioned(
                    left: x - 20,
                    top: y - 20,
                    child: Tooltip(
                      message: '${entry.key}: ${list.length} pack${list.length == 1 ? '' : 's'}',
                      child: InkWell(
                        onTap: () => onSelectCity(entry.key),
                        borderRadius: BorderRadius.circular(999),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              padding: EdgeInsets.symmetric(
                                horizontal: isSelected ? 9 : 7,
                                vertical: isSelected ? 5 : 4,
                              ),
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Colors.white,
                                  width: isSelected ? 2.5 : 1.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: color.withValues(alpha: 0.35),
                                    blurRadius: isSelected ? 12 : 6,
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    hasIssue ? Icons.warning_rounded : Icons.battery_charging_full_rounded,
                                    size: 11,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 2),
                                  Text(
                                    '${list.length}',
                                    style: GoogleFonts.nunitoSans(
                                      color: Colors.white,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              margin: const EdgeInsets.only(top: 2),
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                entry.key,
                                style: GoogleFonts.nunitoSans(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.deepAzure,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              Positioned(
                left: 10,
                top: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.location_on_rounded, size: 13, color: AppColors.deepAzure),
                      const SizedBox(width: 4),
                      Text(
                        'India Fleet · ${cityGroups.length} cities (no API key fallback)',
                        style: GoogleFonts.nunitoSans(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.deepAzure,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (selectedPacks != null && selectedCity != null)
                Positioned(
                  right: 10,
                  bottom: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.deepAzure.withValues(alpha: 0.12),
                          blurRadius: 10,
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          selectedCity!,
                          style: GoogleFonts.baloo2(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.deepAzure,
                          ),
                        ),
                        Text(
                          '${selectedPacks.length} packs · '
                          '${selectedPacks.where((b) => b.status == BatteryStatus.faulty || b.status == BatteryStatus.stolen).length} attention',
                          style: GoogleFonts.nunitoSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _IndiaGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = AppColors.deepAzure.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    for (var i = 1; i < 6; i++) {
      final x = size.width * i / 6;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
      final y = size.height * i / 6;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Simplified geometric silhouette of India for clear visual context.
    final path = Path()
      ..moveTo(size.width * 0.36, size.height * 0.12)
      ..lineTo(size.width * 0.48, size.height * 0.18)
      ..lineTo(size.width * 0.56, size.height * 0.28)
      ..lineTo(size.width * 0.72, size.height * 0.34)
      ..lineTo(size.width * 0.80, size.height * 0.42)
      ..lineTo(size.width * 0.66, size.height * 0.48)
      ..lineTo(size.width * 0.57, size.height * 0.60)
      ..lineTo(size.width * 0.45, size.height * 0.82)
      ..lineTo(size.width * 0.38, size.height * 0.88)
      ..lineTo(size.width * 0.32, size.height * 0.72)
      ..lineTo(size.width * 0.27, size.height * 0.52)
      ..lineTo(size.width * 0.16, size.height * 0.43)
      ..lineTo(size.width * 0.24, size.height * 0.32)
      ..lineTo(size.width * 0.31, size.height * 0.20)
      ..close();

    canvas.drawPath(
      path,
      Paint()..color = Colors.white.withValues(alpha: 0.65),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.skyBlue.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
