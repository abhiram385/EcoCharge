import 'dart:math';

import '../models/mfg_models.dart';
import 'manufacturer_repository.dart';

class MockManufacturerRepository implements ManufacturerRepository {
  MockManufacturerRepository() {
    _seed();
  }

  /// Controls simulated network latency (in ms) for testing loading states.
  int simulatedLatencyMs = 220;

  /// When true, read operations throw a simulated error to demonstrate error states.
  bool simulateError = false;

  late List<Retailer> _retailers;
  late List<BatteryPack> _batteries;
  late List<BatteryAlert> _alerts;
  late List<WarrantyClaim> _claims;
  late List<FirmwareRelease> _firmware;
  late List<BmsParameter> _bmsParams;
  late List<RecoveryIncident> _incidents;
  late List<RecallCampaign> _recalls;
  late List<AuditEntry> _auditLog;

  static const List<DemoAccount> _demoAccounts = [];

  @override
  List<DemoAccount> get demoAccounts => _demoAccounts;

  Future<void> _delay() async {
    if (simulatedLatencyMs > 0) {
      await Future<void>.delayed(Duration(milliseconds: simulatedLatencyMs));
    }
    if (simulateError) {
      throw Exception('Simulated network error. Turn off Error Simulation in Settings and retry.');
    }
  }

  void _addAudit({
    required String actor,
    required String action,
    required AuditCategory category,
    required String target,
    required String details,
    bool destructive = false,
  }) {
    _auditLog.insert(
      0,
      AuditEntry(
        id: 'AUD-${(_auditLog.length + 1001)}',
        timestamp: DateTime.now(),
        actor: actor,
        action: action,
        category: category,
        target: target,
        details: details,
        destructive: destructive,
      ),
    );
  }

  void _seed() {
    final rand = Random(42);
    final now = DateTime.now();

    final cityCoords = <(String, String, double, double)>[
      ('Bengaluru', 'Karnataka', 12.9716, 77.5946),
      ('Mumbai', 'Maharashtra', 19.0760, 72.8777),
      ('New Delhi', 'Delhi', 28.6139, 77.2090),
      ('Hyderabad', 'Telangana', 17.3850, 78.4867),
      ('Pune', 'Maharashtra', 18.5204, 73.8567),
      ('Chennai', 'Tamil Nadu', 13.0827, 80.2707),
      ('Ahmedabad', 'Gujarat', 23.0225, 72.5714),
      ('Kolkata', 'West Bengal', 22.5726, 88.3639),
      ('Jaipur', 'Rajasthan', 26.9124, 75.7873),
      ('Kochi', 'Kerala', 9.9312, 76.2673),
    ];

    const retailerNames = [
      'VoltHub Indiranagar',
      'GreenDrive Andheri',
      'ChargePoint Connaught',
      'Ampere Motors Banjara',
      'Deccan EV Hinjewadi',
      'Coromandel Volt Adyar',
      'Sabarmati EV Navrangpura',
      'Hooghly Charge Salt Lake',
      'PinkCity Power Malviya',
      'Malabar Volt Edappally',
    ];

    const contactNames = [
      'Karthik Rao',
      'Meera Joshi',
      'Vikram Malhotra',
      'Sneha Reddy',
      'Aditya Patil',
      'Divya Subramanian',
      'Nikhil Shah',
      'Saurabh Banerjee',
      'Kavita Sharma',
      'Arjun Menon',
    ];

    _retailers = List.generate(10, (i) {
      final (city, state, lat, lng) = cityCoords[i];
      final status = i == 7 ? RetailerStatus.suspended : (i == 9 ? RetailerStatus.onboarding : RetailerStatus.active);
      return Retailer(
        id: 'RET-${(i + 1).toString().padLeft(3, '0')}',
        name: retailerNames[i],
        city: city,
        state: state,
        contactName: contactNames[i],
        phone: '+91 98${(10000000 + i * 7123456).toString().substring(0, 8)}',
        email: 'ops@${retailerNames[i].toLowerCase().replaceAll(' ', '')}.in',
        status: status,
        permissions: RetailerPermissions(
          canSell: status != RetailerStatus.suspended,
          canSwap: status != RetailerStatus.suspended,
          canSubmitWarranty: true,
          canViewTelemetry: true,
          canInitiateRecall: i < 3,
        ),
        packsAllocated: 0,
        packsSold: 0,
        packsActive: 0,
        openClaims: 0,
        revenueInr: 0,
        avgRating: double.parse((4.1 + rand.nextDouble() * 0.8).toStringAsFixed(1)),
        joinedAt: now.subtract(Duration(days: 180 + i * 48)),
        lat: lat,
        lng: lng,
      );
    });

    const batches = [
      ('EC-2025-Q1', BatteryChemistry.lfp, 'EcoPack 3.2', 3.2, 51.2, 68000.0),
      ('EC-2025-Q2', BatteryChemistry.lfp, 'EcoPack 3.2', 3.2, 51.2, 69500.0),
      ('EC-2025-Q3', BatteryChemistry.nmc, 'EcoPack 4.0 Pro', 4.0, 51.8, 94000.0),
      ('EC-2025-Q4', BatteryChemistry.nmc, 'EcoPack 4.0 Pro', 4.0, 51.8, 96000.0),
      ('EC-2026-Q1', BatteryChemistry.lfp, 'EcoPack 2.2 City', 2.2, 48.0, 48000.0),
      ('EC-2026-Q2', BatteryChemistry.lfp, 'EcoPack 5.1 Max', 5.1, 72.0, 124000.0),
      ('EC-2026-Q3', BatteryChemistry.lto, 'EcoPack 2.2 Fast', 2.2, 48.0, 72000.0),
      ('EC-2026-Q4', BatteryChemistry.nmc, 'EcoPack 4.0 Pro', 4.0, 51.8, 98000.0),
    ];

    const ownerNames = [
      'Aarav Sharma',
      'Isha Verma',
      'Rohan Gupta',
      'Neha Nair',
      'Siddharth Iyer',
      'Pooja Kulkarni',
      'Manish Tiwari',
      'Ritu Patel',
      'Harsh Vardhan',
      'Anjali Menon',
      'Deepak Kumar',
      'Shreya Bose',
    ];

    const fwVersions = ['v2.4.1', 'v2.4.1', 'v2.5.0', 'v2.5.0', 'v2.5.0', 'v2.3.8', 'v2.6.0-beta'];

    final allocatedCount = List<int>.filled(10, 0);
    final soldCount = List<int>.filled(10, 0);
    final activeCount = List<int>.filled(10, 0);
    final revenueSum = List<double>.filled(10, 0);

    _batteries = List.generate(12, (i) {
      final batchIdx = (i * batches.length) ~/ 12;
      final (batchId, chemistry, model, capacity, nominalV, basePrice) = batches[batchIdx];
      final retIdx = i % 10;
      final retailer = _retailers[retIdx];
      final serial = 'EC-${batchId.substring(3, 7)}-${(i + 1001).toString().padLeft(4, '0')}';

      final mfgDaysAgo = (8 - batchIdx) * 75 + rand.nextInt(30);
      final manufacturedAt = now.subtract(Duration(days: mfgDaysAgo));
      final warrantyExpiry = manufacturedAt.add(const Duration(days: 365 * 4));

      // One sample of each situation the screens need to show.
      final status = const [
        BatteryStatus.active, BatteryStatus.charging, BatteryStatus.recycled,
        BatteryStatus.recalled, BatteryStatus.recalled, BatteryStatus.faulty,
        BatteryStatus.stolen, BatteryStatus.active, BatteryStatus.stolen,
        BatteryStatus.inStock, BatteryStatus.inTransit, BatteryStatus.inProduction,
      ][i];

      final isSold = status != BatteryStatus.inProduction &&
          status != BatteryStatus.inTransit &&
          status != BatteryStatus.inStock;

      allocatedCount[retIdx]++;
      if (isSold) {
        soldCount[retIdx]++;
        revenueSum[retIdx] += basePrice;
      }
      if (status == BatteryStatus.active || status == BatteryStatus.charging) {
        activeCount[retIdx]++;
      }

      final ageFactor = (mfgDaysAgo / 700).clamp(0.0, 1.0);
      int soh = (99 - (ageFactor * 14).round() - rand.nextInt(6)).clamp(62, 100);
      if (status == BatteryStatus.faulty) soh = (62 + rand.nextInt(14)).clamp(58, 76);
      if (status == BatteryStatus.recycled) soh = 54;
      final soc = status == BatteryStatus.inProduction
          ? 35
          : status == BatteryStatus.recycled
              ? 8
              : (18 + rand.nextInt(78));
      final cycles = (ageFactor * 420 + rand.nextInt(90)).round();
      final avgTemp = status == BatteryStatus.faulty
          ? 44.0 + rand.nextDouble() * 8
          : 27.0 + rand.nextDouble() * 11;
      final maxTemp = avgTemp + 2.2 + rand.nextDouble() * 4.5;
      final currentA = status == BatteryStatus.charging
          ? 12.0 + rand.nextDouble() * 18.0
          : (status == BatteryStatus.active ? -(4.0 + rand.nextDouble() * 22.0) : 0.0);

      final cellBaseV = chemistry == BatteryChemistry.lfp
          ? 3.22
          : (chemistry == BatteryChemistry.lto ? 2.40 : 3.72);
      final cells = List.generate(16, (c) {
        final drift = status == BatteryStatus.faulty && c == 6
            ? -0.26
            : (rand.nextDouble() - 0.5) * 0.06;
        final cellV = double.parse((cellBaseV + drift).toStringAsFixed(3));
        final cellTemp = double.parse((avgTemp + (rand.nextDouble() - 0.5) * 3.0).toStringAsFixed(1));
        return CellReading(
          index: c + 1,
          voltageV: cellV,
          tempC: cellTemp,
          balanced: drift.abs() < 0.04,
        );
      });

      final faults = <FaultRecord>[];
      if (status == BatteryStatus.faulty || status == BatteryStatus.recalled) {
        faults.add(FaultRecord(
          code: status == BatteryStatus.recalled ? 'BMS-REC-03' : 'BMS-THM-12',
          title: status == BatteryStatus.recalled
              ? 'Batch thermal runaway mitigation advisory'
              : 'Cell #7 undervoltage / thermal delta exceeded',
          severity: AlertSeverity.critical,
          timestamp: now.subtract(Duration(hours: 6 + rand.nextInt(96))),
          resolved: false,
          note: 'Flagged automatically by cloud BMS telemetry.',
        ));
      } else if (i % 9 == 0) {
        faults.add(FaultRecord(
          code: 'BMS-BAL-04',
          title: 'Passive cell balancing cycle extended',
          severity: AlertSeverity.warning,
          timestamp: now.subtract(Duration(days: 5 + rand.nextInt(25))),
          resolved: true,
          note: 'Resolved automatically after full AC top-up.',
        ));
      }

      final lifecycle = <LifecycleEvent>[
        LifecycleEvent(
          stage: LifecycleStage.production,
          title: 'Pack assembled',
          detail: 'Line B • $batchId ($model)',
          timestamp: manufacturedAt,
          actor: 'Pune Gigafactory MES',
          location: 'Pune, Maharashtra',
        ),
        if (status != BatteryStatus.inProduction) ...[
          LifecycleEvent(
            stage: LifecycleStage.qualityCheck,
            title: 'End-of-line QC passed',
            detail: 'IR, hipot & BMS flash verified',
            timestamp: manufacturedAt.add(const Duration(days: 2)),
            actor: 'QA Station #4',
            location: 'Pune, Maharashtra',
          ),
          LifecycleEvent(
            stage: LifecycleStage.dispatch,
            title: 'Dispatched to partner',
            detail: 'Shipment to ${retailer.name}',
            timestamp: manufacturedAt.add(const Duration(days: 5)),
            actor: 'EcoCharge Logistics',
            location: 'Pune → ${retailer.city}',
          ),
        ],
        if (status != BatteryStatus.inProduction && status != BatteryStatus.inTransit)
          LifecycleEvent(
            stage: LifecycleStage.retail,
            title: 'Received at retailer',
            detail: 'Checked into ${retailer.name} inventory',
            timestamp: manufacturedAt.add(const Duration(days: 8)),
            actor: retailer.contactName,
            location: retailer.city,
          ),
        if (isSold)
          LifecycleEvent(
            stage: LifecycleStage.active,
            title: 'Activated by customer',
            detail: 'Paired to EcoCharge app & warranty started',
            timestamp: manufacturedAt.add(const Duration(days: 15)),
            actor: ownerNames[i % ownerNames.length],
            location: retailer.city,
          ),
        if (status == BatteryStatus.faulty)
          LifecycleEvent(
            stage: LifecycleStage.service,
            title: 'Fault flagged for service',
            detail: 'Awaiting retailer diagnostic intake',
            timestamp: now.subtract(const Duration(hours: 18)),
            actor: 'Cloud BMS Monitor',
            location: retailer.city,
          ),
        if (status == BatteryStatus.recalled)
          LifecycleEvent(
            stage: LifecycleStage.recall,
            title: 'Included in RC-2026-01',
            detail: 'Batch $batchId thermal harness inspection',
            timestamp: now.subtract(const Duration(days: 9)),
            actor: 'Safety Compliance Team',
            location: retailer.city,
          ),
        if (status == BatteryStatus.recycled)
          LifecycleEvent(
            stage: LifecycleStage.recycling,
            title: 'Sent to certified recycler',
            detail: 'Recovered 94% Li/Co/Ni material mass',
            timestamp: now.subtract(const Duration(days: 22)),
            actor: 'GreenLoop Recyclers',
            location: retailer.city,
          ),
      ];

      final owner = isSold ? ownerNames[i % ownerNames.length] : null;
      final ownerPhone = isSold ? '+91 97${(10000000 + i * 31987).toString().substring(0, 8)}' : null;
      final lat = retailer.lat + (rand.nextDouble() - 0.5) * 0.14;
      final lng = retailer.lng + (rand.nextDouble() - 0.5) * 0.14;

      return BatteryPack(
        id: 'BAT-${(i + 1).toString().padLeft(4, '0')}',
        serial: serial,
        batchId: batchId,
        model: model,
        chemistry: chemistry,
        capacityKwh: capacity,
        nominalVoltage: nominalV,
        status: status,
        socPct: soc,
        sohPct: soh,
        currentA: double.parse(currentA.toStringAsFixed(1)),
        avgTempC: double.parse(avgTemp.toStringAsFixed(1)),
        maxTempC: double.parse(maxTemp.toStringAsFixed(1)),
        chargeCycles: cycles,
        firmwareVersion: fwVersions[i % fwVersions.length],
        cells: cells,
        faults: faults,
        ownerName: owner,
        ownerPhone: ownerPhone,
        retailerId: retailer.id,
        retailerName: retailer.name,
        city: retailer.city,
        lat: lat,
        lng: lng,
        warrantyExpiry: warrantyExpiry,
        manufacturedAt: manufacturedAt,
        lastSeenAt: now.subtract(Duration(minutes: 2 + rand.nextInt(180))),
        priceInr: basePrice,
        lifecycle: lifecycle,
        recoveryFlagged: status == BatteryStatus.stolen,
      );
    });

    // Seed alerts from faulty / recalled / stolen packs + a few warnings/info.
    final faultyPacks = _batteries.where((b) => b.status == BatteryStatus.faulty || b.status == BatteryStatus.stolen).toList();
    _alerts = [];
    for (var i = 0; i < faultyPacks.length && i < 10; i++) {
      final b = faultyPacks[i];
      _alerts.add(BatteryAlert(
        id: 'ALT-${(i + 101)}',
        batterySerial: b.serial,
        title: b.status == BatteryStatus.stolen
            ? 'Geofence breach / Theft alert'
            : 'Thermal delta & cell imbalance',
        message: b.status == BatteryStatus.stolen
            ? 'Pack ${b.serial} reported unauthorized movement outside ${b.city} zone.'
            : 'Max temperature reached ${b.maxTempC}°C with cell voltage spread >200mV.',
        severity: AlertSeverity.critical,
        status: i == 0 ? AlertStatus.open : (i % 3 == 0 ? AlertStatus.assigned : AlertStatus.open),
        city: b.city,
        assignedTo: i % 3 == 0 ? 'Rohan Kulkarni' : null,
        createdAt: now.subtract(Duration(hours: 2 + i * 7)),
        updatedAt: now.subtract(Duration(hours: 1 + i * 4)),
      ));
    }
    for (var i = 0; i < 6; i++) {
      final b = _batteries[const [0, 1, 3, 4, 7, 2][i]];
      _alerts.add(BatteryAlert(
        id: 'ALT-${(i + 201)}',
        batterySerial: b.serial,
        title: i.isEven ? 'High charge cycle aging warning' : 'Delayed BMS heartbeat',
        message: i.isEven
            ? 'Pack crossed ${b.chargeCycles} cycles; SoH trending at ${b.sohPct}%.'
            : 'Telemetry packet delayed by 42 minutes in ${b.city}.',
        severity: i < 4 ? AlertSeverity.warning : AlertSeverity.info,
        status: i == 5 ? AlertStatus.resolved : (i == 4 ? AlertStatus.acknowledged : AlertStatus.open),
        city: b.city,
        assignedTo: i == 5 ? 'Ananya Deshmukh' : null,
        resolutionNote: i == 5 ? 'Signal recovered automatically.' : null,
        createdAt: now.subtract(Duration(days: 1 + i)),
        updatedAt: now.subtract(Duration(hours: 6 + i * 3)),
      ));
    }

    // Seed warranty claims.
    final claimCounts = List<int>.filled(10, 0);
    _claims = List.generate(6, (i) {
      final b = _batteries[const [5, 3, 4, 0, 7, 1][i]];
      final retIdx = _retailers.indexWhere((r) => r.id == b.retailerId);
      final status = i < 2
          ? ClaimStatus.pending
          : (i < 4 ? ClaimStatus.underReview : (i < 5 ? ClaimStatus.approved : ClaimStatus.rejected));
      if (retIdx >= 0 && (status == ClaimStatus.pending || status == ClaimStatus.underReview)) {
        claimCounts[retIdx]++;
      }
      return WarrantyClaim(
        id: 'CLM-2026-${(i + 1).toString().padLeft(3, '0')}',
        batterySerial: b.serial,
        batchId: b.batchId,
        retailerId: b.retailerId,
        retailerName: b.retailerName,
        customerName: b.ownerName ?? 'Walk-in Fleet Customer',
        issueTitle: i % 3 == 0
            ? 'Rapid SoH drop under 78%'
            : (i % 3 == 1 ? 'Charge port thermal cutoff' : 'Intermittent BMS CAN error'),
        description: 'Retailer logged repeatable fault during load test at ${b.city} hub. Pack is within 4-year warranty.',
        estimatedCostInr: 18500.0 + (i % 4) * 9500.0,
        status: status,
        submittedAt: now.subtract(Duration(days: 2 + i * 3)),
        evidence: [
          EvidenceItem(
            title: 'BMS Snapshot (${b.serial})',
            type: 'telemetry',
            summary: 'SoH ${b.sohPct}% · Max Temp ${b.maxTempC}°C · ${b.chargeCycles} cycles',
          ),
          const EvidenceItem(
            title: 'Connector Inspection Photo',
            type: 'photo',
            summary: 'Minor discoloration around terminal pin B.',
          ),
          EvidenceItem(
            title: 'Original Sale Invoice',
            type: 'invoice',
            summary: 'Billed ₹${b.priceInr.toStringAsFixed(0)} via ${b.retailerName}',
          ),
        ],
        decisionReason: status == ClaimStatus.approved
            ? 'Verified batch defect within warranty coverage.'
            : (status == ClaimStatus.rejected ? 'Evidence shows physical water ingress outside warranty.' : null),
        decidedBy: status == ClaimStatus.approved || status == ClaimStatus.rejected ? 'Ananya Deshmukh' : null,
        decidedAt: status == ClaimStatus.approved || status == ClaimStatus.rejected
            ? now.subtract(Duration(days: i))
            : null,
      );
    });

    // Update retailer rollups so numbers match the 12 batteries and claims exactly.
    _retailers = List.generate(_retailers.length, (i) {
      final r = _retailers[i];
      return Retailer(
        id: r.id,
        name: r.name,
        city: r.city,
        state: r.state,
        contactName: r.contactName,
        phone: r.phone,
        email: r.email,
        status: r.status,
        permissions: r.permissions,
        packsAllocated: allocatedCount[i],
        packsSold: soldCount[i],
        packsActive: activeCount[i],
        openClaims: claimCounts[i],
        revenueInr: revenueSum[i],
        avgRating: r.avgRating,
        joinedAt: r.joinedAt,
        lat: r.lat,
        lng: r.lng,
      );
    });

    // Firmware releases.
    _firmware = [
      FirmwareRelease(
        version: 'v2.6.0-beta',
        releaseDate: now.subtract(const Duration(days: 4)),
        notes: 'Adaptive fast-charge taper above 42°C and improved cell balancing accuracy.',
        compatibleChemistries: const [BatteryChemistry.lfp, BatteryChemistry.nmc],
        isMandatory: false,
        targetCount: 10,
        rolledOutCount: 2,
        failedCount: 0,
        status: RolloutStatus.rollingOut,
      ),
      FirmwareRelease(
        version: 'v2.5.0',
        releaseDate: now.subtract(const Duration(days: 48)),
        notes: 'Improved SoC Kalman filter and offline telemetry buffering.',
        compatibleChemistries: const [BatteryChemistry.lfp, BatteryChemistry.nmc, BatteryChemistry.lto],
        isMandatory: true,
        targetCount: 12,
        rolledOutCount: 10,
        failedCount: 1,
        status: RolloutStatus.rollingOut,
      ),
      FirmwareRelease(
        version: 'v2.4.1',
        releaseDate: now.subtract(const Duration(days: 120)),
        notes: 'Thermal runaway pre-warning threshold refinement.',
        compatibleChemistries: const [BatteryChemistry.lfp, BatteryChemistry.nmc],
        isMandatory: true,
        targetCount: 11,
        rolledOutCount: 11,
        failedCount: 0,
        status: RolloutStatus.completed,
      ),
      FirmwareRelease(
        version: 'v2.3.8',
        releaseDate: now.subtract(const Duration(days: 240)),
        notes: 'Legacy LTO/LFP pack stabilization patch.',
        compatibleChemistries: const [BatteryChemistry.lfp, BatteryChemistry.lto],
        isMandatory: false,
        targetCount: 6,
        rolledOutCount: 6,
        failedCount: 0,
        status: RolloutStatus.completed,
      ),
    ];

    // BMS Parameters with safe min/max bounds.
    _bmsParams = const [
      BmsParameter(
        key: 'max_charge_temp',
        label: 'Max Charge Temperature',
        unit: '°C',
        description: 'Upper cell temperature cutoff during fast charging.',
        value: 45,
        defaultValue: 45,
        minSafe: 35,
        maxSafe: 52,
        step: 1,
        isCritical: true,
      ),
      BmsParameter(
        key: 'max_discharge_temp',
        label: 'Max Discharge Temperature',
        unit: '°C',
        description: 'Thermal derating ceiling while riding.',
        value: 55,
        defaultValue: 55,
        minSafe: 45,
        maxSafe: 65,
        step: 1,
        isCritical: true,
      ),
      BmsParameter(
        key: 'over_voltage_cutoff',
        label: 'Cell Over-Voltage Cutoff',
        unit: 'V',
        description: 'Per-cell voltage threshold to halt charging.',
        value: 4.18,
        defaultValue: 4.18,
        minSafe: 4.05,
        maxSafe: 4.25,
        step: 0.01,
        isCritical: true,
      ),
      BmsParameter(
        key: 'under_voltage_cutoff',
        label: 'Cell Under-Voltage Cutoff',
        unit: 'V',
        description: 'Per-cell voltage floor to protect longevity.',
        value: 2.85,
        defaultValue: 2.85,
        minSafe: 2.60,
        maxSafe: 3.10,
        step: 0.05,
      ),
      BmsParameter(
        key: 'max_charge_current',
        label: 'Max Charge Current',
        unit: 'A',
        description: 'Sustained DC input limit for swap cabinets.',
        value: 32,
        defaultValue: 32,
        minSafe: 10,
        maxSafe: 50,
        step: 2,
      ),
      BmsParameter(
        key: 'balance_delta_mv',
        label: 'Balancing Trigger Delta',
        unit: 'mV',
        description: 'Minimum cell spread before passive balancing starts.',
        value: 25,
        defaultValue: 25,
        minSafe: 10,
        maxSafe: 60,
        step: 5,
      ),
      BmsParameter(
        key: 'soc_reserve',
        label: 'Reserve SoC Buffer',
        unit: '%',
        description: 'Hidden bottom buffer reserved for emergency limp mode.',
        value: 5,
        defaultValue: 5,
        minSafe: 2,
        maxSafe: 12,
        step: 1,
      ),
      BmsParameter(
        key: 'telemetry_interval',
        label: 'Telemetry Upload Interval',
        unit: 's',
        description: 'Reporting frequency to cloud BMS when active.',
        value: 30,
        defaultValue: 30,
        minSafe: 10,
        maxSafe: 120,
        step: 5,
      ),
    ];

    // Recovery incidents (matching stolen batteries).
    final stolenPacks = _batteries.where((b) => b.status == BatteryStatus.stolen).toList();
    _incidents = List.generate(stolenPacks.length, (i) {
      final b = stolenPacks[i];
      return RecoveryIncident(
        id: 'INC-2026-${(i + 1).toString().padLeft(2, '0')}',
        batterySerial: b.serial,
        ownerName: b.ownerName ?? 'Registered Owner',
        city: b.city,
        lat: b.lat,
        lng: b.lng,
        status: i == 0 ? RecoveryStatus.immobilized : (i == 1 ? RecoveryStatus.tracking : RecoveryStatus.flagged),
        reportedAt: now.subtract(Duration(hours: 14 + i * 26)),
        lastPingAt: now.subtract(Duration(minutes: 4 + i * 11)),
        policeRef: 'FIR/${b.city.substring(0, 3).toUpperCase()}/2026/${4821 + i * 37}',
        immobilizeEnabled: i == 0,
        timeline: [
          IncidentEvent(
            timestamp: now.subtract(Duration(hours: 14 + i * 26)),
            title: 'Pack flagged as stolen',
            detail: 'Reported by owner via EcoCharge support.',
            actor: 'Support Desk',
          ),
          IncidentEvent(
            timestamp: now.subtract(Duration(hours: 12 + i * 26)),
            title: 'Live tracking escalated',
            detail: 'Telemetry interval locked to 10s.',
            actor: 'Ananya Deshmukh',
          ),
          if (i == 0)
            IncidentEvent(
              timestamp: now.subtract(const Duration(hours: 5)),
              title: 'Remote immobilize engaged',
              detail: 'Charge/discharge MOSFETs locked on next handshake.',
              actor: 'Rohan Kulkarni',
            ),
        ],
      );
    });

    // Recall campaigns.
    _recalls = [
      RecallCampaign(
        id: 'RC-2026-01',
        title: 'Thermal Harness Inspection — Q3 2025 NMC',
        batchId: 'EC-2025-Q3',
        reason: 'Connector clip tolerance drift observed in humid coastal climates.',
        severity: AlertSeverity.critical,
        createdAt: now.subtract(const Duration(days: 18)),
        targetCount: 2,
        completedCount: 1,
        status: RecallStatus.active,
        affectedCities: const ['Mumbai', 'Chennai', 'Kochi', 'Bengaluru'],
      ),
      RecallCampaign(
        id: 'RC-2025-04',
        title: 'Firmware Seal Check — Q1 2025 LFP',
        batchId: 'EC-2025-Q1',
        reason: 'Routine gasket replacement for monsoon IP67 compliance.',
        severity: AlertSeverity.warning,
        createdAt: now.subtract(const Duration(days: 92)),
        targetCount: 2,
        completedCount: 2,
        status: RecallStatus.completed,
        affectedCities: const ['Pune', 'Mumbai', 'Ahmedabad'],
      ),
    ];

    // Initial audit log.
    _auditLog = [
      AuditEntry(
        id: 'AUD-1005',
        timestamp: now.subtract(const Duration(hours: 5)),
        actor: 'Rohan Kulkarni',
        action: 'IMMOBILIZE_ENABLED',
        category: AuditCategory.recovery,
        target: stolenPacks.isNotEmpty ? stolenPacks.first.serial : 'EC-2025-1013',
        details: 'Remote immobilize engaged for active theft incident INC-2026-01.',
        destructive: true,
      ),
      AuditEntry(
        id: 'AUD-1004',
        timestamp: now.subtract(const Duration(days: 1)),
        actor: 'Ananya Deshmukh',
        action: 'RETAILER_SUSPENDED',
        category: AuditCategory.retailer,
        target: 'Hooghly Charge Salt Lake',
        details: 'Pending KYC renewal and SLA audit.',
        destructive: true,
      ),
      AuditEntry(
        id: 'AUD-1003',
        timestamp: now.subtract(const Duration(days: 2)),
        actor: 'Rohan Kulkarni',
        action: 'FIRMWARE_ROLLOUT_STARTED',
        category: AuditCategory.firmware,
        target: 'v2.6.0-beta',
        details: 'Canary rollout started at 15% across LFP/NMC packs.',
        destructive: true,
      ),
      AuditEntry(
        id: 'AUD-1002',
        timestamp: now.subtract(const Duration(days: 4)),
        actor: 'Ananya Deshmukh',
        action: 'WARRANTY_APPROVED',
        category: AuditCategory.warranty,
        target: 'CLM-2026-005',
        details: 'Approved replacement estimate ₹18,500.',
      ),
      AuditEntry(
        id: 'AUD-1001',
        timestamp: now.subtract(const Duration(days: 9)),
        actor: 'Safety Compliance Team',
        action: 'RECALL_CREATED',
        category: AuditCategory.recall,
        target: 'RC-2026-01',
        details: 'Initiated batch recall for EC-2025-Q3 (2 units).',
        destructive: true,
      ),
    ];
  }

  @override
  Future<DemoAccount?> authenticate(String username, String password) async {
    await _delay();
    final u = username.trim().toLowerCase();
    for (final acct in _demoAccounts) {
      if (acct.username.toLowerCase() == u && acct.password == password) {
        _addAudit(
          actor: acct.displayName,
          action: 'LOGIN',
          category: AuditCategory.auth,
          target: acct.username,
          details: 'Signed in via demo credentials (${acct.role.label}).',
        );
        return acct;
      }
    }
    return null;
  }

  @override
  Future<DashboardSummary> getDashboardSummary() async {
    await _delay();
    final produced = _batteries.length;
    final sold = _batteries.where((b) =>
        b.status != BatteryStatus.inProduction &&
        b.status != BatteryStatus.inTransit &&
        b.status != BatteryStatus.inStock).length;
    final active = _batteries.where((b) => b.status == BatteryStatus.active || b.status == BatteryStatus.charging).length;
    final faulty = _batteries.where((b) => b.status == BatteryStatus.faulty).length;
    final recalled = _batteries.where((b) => b.status == BatteryStatus.recalled).length;
    final stolen = _batteries.where((b) => b.status == BatteryStatus.stolen).length;
    final avgSoh = _batteries.isEmpty
        ? 0.0
        : _batteries.fold<int>(0, (sum, b) => sum + b.sohPct) / _batteries.length;
    final revenue = _retailers.fold<double>(0, (sum, r) => sum + r.revenueInr);

    final buckets = <String, int>{
      '90–100%': _batteries.where((b) => b.sohPct >= 90).length,
      '80–89%': _batteries.where((b) => b.sohPct >= 80 && b.sohPct < 90).length,
      '70–79%': _batteries.where((b) => b.sohPct >= 70 && b.sohPct < 80).length,
      '<70%': _batteries.where((b) => b.sohPct < 70).length,
    };

    const trend = [
      FaultTrendPoint(label: 'Jul', critical: 3, warning: 7, info: 10),
      FaultTrendPoint(label: 'Aug', critical: 4, warning: 9, info: 12),
      FaultTrendPoint(label: 'Sep', critical: 6, warning: 11, info: 9),
      FaultTrendPoint(label: 'Oct', critical: 5, warning: 8, info: 14),
      FaultTrendPoint(label: 'Nov', critical: 4, warning: 6, info: 11),
      FaultTrendPoint(label: 'Dec', critical: 2, warning: 5, info: 8),
    ];

    final recentCritical = _alerts
        .where((a) => a.severity == AlertSeverity.critical && a.status != AlertStatus.resolved)
        .take(5)
        .toList();

    return DashboardSummary(
      produced: produced,
      sold: sold,
      active: active,
      faulty: faulty,
      recalled: recalled,
      stolen: stolen,
      avgSoh: avgSoh,
      fleetRevenueInr: revenue,
      openCriticalAlerts: _alerts.where((a) => a.severity == AlertSeverity.critical && a.status != AlertStatus.resolved).length,
      pendingClaims: _claims.where((c) => c.status == ClaimStatus.pending || c.status == ClaimStatus.underReview).length,
      healthBuckets: buckets,
      faultTrend: trend,
      recentCriticalAlerts: recentCritical,
    );
  }

  @override
  Future<List<BatteryPack>> getBatteries() async {
    await _delay();
    return List.unmodifiable(_batteries);
  }

  @override
  Future<BatteryPack?> getBatteryBySerial(String serial) async {
    await _delay();
    for (final b in _batteries) {
      if (b.serial == serial) return b;
    }
    return null;
  }

  @override
  Future<BatteryPack> registerBattery({
    required String serial,
    required String batchId,
    required String model,
    required BatteryChemistry chemistry,
    required double capacityKwh,
    required double nominalVoltage,
    required String retailerId,
    required double priceInr,
    required String actor,
  }) async {
    await _delay();
    final retailer = _retailers.firstWhere((r) => r.id == retailerId, orElse: () => _retailers.first);
    final now = DateTime.now();
    final baseV = chemistry == BatteryChemistry.lfp ? 3.25 : (chemistry == BatteryChemistry.lto ? 2.40 : 3.72);
    final pack = BatteryPack(
      id: 'BAT-${(_batteries.length + 1).toString().padLeft(4, '0')}',
      serial: serial.trim().toUpperCase(),
      batchId: batchId,
      model: model,
      chemistry: chemistry,
      capacityKwh: capacityKwh,
      nominalVoltage: nominalVoltage,
      status: BatteryStatus.inProduction,
      socPct: 40,
      sohPct: 100,
      currentA: 0,
      avgTempC: 26.5,
      maxTempC: 27.8,
      chargeCycles: 0,
      firmwareVersion: 'v2.6.0-beta',
      cells: List.generate(
        16,
        (i) => CellReading(index: i + 1, voltageV: baseV, tempC: 26.5, balanced: true),
      ),
      faults: const [],
      ownerName: null,
      ownerPhone: null,
      retailerId: retailer.id,
      retailerName: retailer.name,
      city: retailer.city,
      lat: retailer.lat,
      lng: retailer.lng,
      warrantyExpiry: now.add(const Duration(days: 365 * 4)),
      manufacturedAt: now,
      lastSeenAt: now,
      priceInr: priceInr,
      lifecycle: [
        LifecycleEvent(
          stage: LifecycleStage.production,
          title: 'Pack registered',
          detail: 'Added to $batchId ($model) for ${retailer.name}',
          timestamp: now,
          actor: actor,
          location: 'Pune, Maharashtra',
        ),
      ],
    );
    _batteries.insert(0, pack);
    final rIdx = _retailers.indexWhere((r) => r.id == retailer.id);
    if (rIdx >= 0) {
      _retailers[rIdx] = _retailers[rIdx].copyWith(packsAllocated: _retailers[rIdx].packsAllocated + 1);
    }
    _addAudit(
      actor: actor,
      action: 'BATTERY_REGISTERED',
      category: AuditCategory.battery,
      target: pack.serial,
      details: 'Registered $model (${chemistry.label}, ${capacityKwh}kWh) in batch $batchId.',
    );
    return pack;
  }

  @override
  Future<List<BatteryAlert>> getAlerts() async {
    await _delay();
    return List.unmodifiable(_alerts);
  }

  @override
  Future<BatteryAlert> updateAlertStatus({
    required String alertId,
    required AlertStatus status,
    String? assignedTo,
    String? resolutionNote,
    required String actor,
  }) async {
    await _delay();
    final idx = _alerts.indexWhere((a) => a.id == alertId);
    if (idx < 0) throw Exception('Alert $alertId not found');
    final updated = _alerts[idx].copyWith(
      status: status,
      assignedTo: assignedTo ?? _alerts[idx].assignedTo,
      resolutionNote: resolutionNote ?? _alerts[idx].resolutionNote,
      updatedAt: DateTime.now(),
    );
    _alerts[idx] = updated;
    _addAudit(
      actor: actor,
      action: 'ALERT_${status.name.toUpperCase()}',
      category: AuditCategory.alert,
      target: '${updated.id} (${updated.batterySerial})',
      details: resolutionNote ?? (assignedTo != null ? 'Assigned to $assignedTo.' : 'Status set to ${status.label}.'),
    );
    return updated;
  }

  @override
  Future<List<Retailer>> getRetailers() async {
    await _delay();
    return List.unmodifiable(_retailers);
  }

  @override
  Future<Retailer> createRetailer({
    required String name,
    required String city,
    required String state,
    required String contactName,
    required String phone,
    required String email,
    required int packsAllocated,
    required String actor,
  }) async {
    await _delay();
    final ret = Retailer(
      id: 'RET-${(_retailers.length + 1).toString().padLeft(3, '0')}',
      name: name.trim(),
      city: city.trim(),
      state: state.trim(),
      contactName: contactName.trim(),
      phone: phone.trim(),
      email: email.trim(),
      status: RetailerStatus.onboarding,
      permissions: const RetailerPermissions(canInitiateRecall: false),
      packsAllocated: packsAllocated,
      packsSold: 0,
      packsActive: 0,
      openClaims: 0,
      revenueInr: 0,
      avgRating: 4.5,
      joinedAt: DateTime.now(),
      lat: 19.0760,
      lng: 72.8777,
    );
    _retailers.insert(0, ret);
    _addAudit(
      actor: actor,
      action: 'RETAILER_CREATED',
      category: AuditCategory.retailer,
      target: ret.name,
      details: 'Onboarded in $city, $state with $packsAllocated initial packs allocated.',
    );
    return ret;
  }

  @override
  Future<Retailer> setRetailerStatus({
    required String retailerId,
    required RetailerStatus status,
    required String reason,
    required String actor,
  }) async {
    await _delay();
    final idx = _retailers.indexWhere((r) => r.id == retailerId);
    if (idx < 0) throw Exception('Retailer not found');
    final updated = _retailers[idx].copyWith(status: status);
    _retailers[idx] = updated;
    _addAudit(
      actor: actor,
      action: status == RetailerStatus.suspended ? 'RETAILER_SUSPENDED' : 'RETAILER_ACTIVATED',
      category: AuditCategory.retailer,
      target: updated.name,
      details: reason,
      destructive: status == RetailerStatus.suspended,
    );
    return updated;
  }

  @override
  Future<Retailer> updateRetailerPermissions({
    required String retailerId,
    required RetailerPermissions permissions,
    required String actor,
  }) async {
    await _delay();
    final idx = _retailers.indexWhere((r) => r.id == retailerId);
    if (idx < 0) throw Exception('Retailer not found');
    final updated = _retailers[idx].copyWith(permissions: permissions);
    _retailers[idx] = updated;
    _addAudit(
      actor: actor,
      action: 'RETAILER_PERMISSIONS_UPDATED',
      category: AuditCategory.retailer,
      target: updated.name,
      details:
          'sell=${permissions.canSell}, swap=${permissions.canSwap}, warranty=${permissions.canSubmitWarranty}, telemetry=${permissions.canViewTelemetry}, recall=${permissions.canInitiateRecall}',
    );
    return updated;
  }

  @override
  Future<List<WarrantyClaim>> getWarrantyClaims() async {
    await _delay();
    return List.unmodifiable(_claims);
  }

  @override
  Future<WarrantyClaim> decideClaim({
    required String claimId,
    required ClaimStatus status,
    required String reason,
    required String actor,
  }) async {
    await _delay();
    final idx = _claims.indexWhere((c) => c.id == claimId);
    if (idx < 0) throw Exception('Claim not found');
    final old = _claims[idx];
    final updated = old.copyWith(
      status: status,
      decisionReason: reason,
      decidedBy: actor,
      decidedAt: DateTime.now(),
    );
    _claims[idx] = updated;
    final rIdx = _retailers.indexWhere((r) => r.id == old.retailerId);
    if (rIdx >= 0 && (old.status == ClaimStatus.pending || old.status == ClaimStatus.underReview)) {
      _retailers[rIdx] = _retailers[rIdx].copyWith(
        openClaims: max(0, _retailers[rIdx].openClaims - 1),
      );
    }
    _addAudit(
      actor: actor,
      action: 'WARRANTY_${status.name.toUpperCase()}',
      category: AuditCategory.warranty,
      target: '${updated.id} (${updated.batterySerial})',
      details: reason,
      destructive: status == ClaimStatus.rejected,
    );
    return updated;
  }

  @override
  Future<List<FirmwareRelease>> getFirmwareReleases() async {
    await _delay();
    return List.unmodifiable(_firmware);
  }

  @override
  Future<FirmwareRelease> startFirmwareRollout({
    required String version,
    required int stagePct,
    required String actor,
  }) async {
    await _delay();
    final idx = _firmware.indexWhere((f) => f.version == version);
    if (idx < 0) throw Exception('Firmware $version not found');
    final old = _firmware[idx];
    final nextCount = max(old.rolledOutCount, ((old.targetCount * stagePct) / 100).round()).clamp(0, old.targetCount);
    final updated = old.copyWith(
      rolledOutCount: nextCount,
      status: nextCount >= old.targetCount ? RolloutStatus.completed : RolloutStatus.rollingOut,
    );
    _firmware[idx] = updated;
    _addAudit(
      actor: actor,
      action: 'FIRMWARE_PUSH',
      category: AuditCategory.firmware,
      target: version,
      details: 'Staged rollout pushed to $stagePct% ($nextCount/${old.targetCount} packs).',
      destructive: true,
    );
    return updated;
  }

  @override
  Future<FirmwareRelease> advanceFirmwareRollout({
    required String version,
    required String actor,
  }) async {
    await _delay();
    final idx = _firmware.indexWhere((f) => f.version == version);
    if (idx < 0) throw Exception('Firmware $version not found');
    final old = _firmware[idx];
    final step = max(1, (old.targetCount * 0.2).round());
    final nextCount = (old.rolledOutCount + step).clamp(0, old.targetCount);
    final updated = old.copyWith(
      rolledOutCount: nextCount,
      status: nextCount >= old.targetCount ? RolloutStatus.completed : RolloutStatus.rollingOut,
    );
    _firmware[idx] = updated;
    _addAudit(
      actor: actor,
      action: 'FIRMWARE_STAGE_ADVANCED',
      category: AuditCategory.firmware,
      target: version,
      details: 'Advanced rollout to $nextCount/${old.targetCount} packs.',
    );
    return updated;
  }

  @override
  Future<FirmwareRelease> pauseFirmwareRollout({
    required String version,
    required String actor,
  }) async {
    await _delay();
    final idx = _firmware.indexWhere((f) => f.version == version);
    if (idx < 0) throw Exception('Firmware $version not found');
    final updated = _firmware[idx].copyWith(status: RolloutStatus.paused);
    _firmware[idx] = updated;
    _addAudit(
      actor: actor,
      action: 'FIRMWARE_ROLLOUT_PAUSED',
      category: AuditCategory.firmware,
      target: version,
      details: 'Rollout paused at ${updated.rolledOutCount}/${updated.targetCount} packs.',
      destructive: true,
    );
    return updated;
  }

  @override
  Future<List<BmsParameter>> getBmsParameters() async {
    await _delay();
    return List.unmodifiable(_bmsParams);
  }

  @override
  Future<BmsParameter> updateBmsParameter({
    required String key,
    required double value,
    required String actor,
  }) async {
    await _delay();
    final idx = _bmsParams.indexWhere((p) => p.key == key);
    if (idx < 0) throw Exception('Parameter $key not found');
    final param = _bmsParams[idx];
    if (value < param.minSafe || value > param.maxSafe) {
      throw Exception('${param.label} must be between ${param.minSafe} and ${param.maxSafe} ${param.unit}.');
    }
    final updated = param.copyWith(value: value);
    _bmsParams[idx] = updated;
    _addAudit(
      actor: actor,
      action: 'BMS_PARAM_UPDATED',
      category: AuditCategory.bms,
      target: param.label,
      details: 'Changed from ${param.value} to $value ${param.unit}.',
      destructive: param.isCritical,
    );
    return updated;
  }

  @override
  Future<List<RecoveryIncident>> getRecoveryIncidents() async {
    await _delay();
    return List.unmodifiable(_incidents);
  }

  @override
  Future<RecoveryIncident> flagBatteryStolen({
    required String serial,
    required String policeRef,
    required String note,
    required String actor,
  }) async {
    await _delay();
    final bIdx = _batteries.indexWhere((b) => b.serial == serial);
    if (bIdx < 0) throw Exception('Battery $serial not found');
    final pack = _batteries[bIdx];
    final now = DateTime.now();
    _batteries[bIdx] = pack.copyWith(
      status: BatteryStatus.stolen,
      recoveryFlagged: true,
      lastSeenAt: now,
      lifecycle: [
        ...pack.lifecycle,
        LifecycleEvent(
          stage: LifecycleStage.service,
          title: 'Flagged for recovery',
          detail: note,
          timestamp: now,
          actor: actor,
          location: pack.city,
        ),
      ],
    );
    final inc = RecoveryIncident(
      id: 'INC-2026-${(_incidents.length + 1).toString().padLeft(2, '0')}',
      batterySerial: serial,
      ownerName: pack.ownerName ?? 'Registered Owner',
      city: pack.city,
      lat: pack.lat,
      lng: pack.lng,
      status: RecoveryStatus.flagged,
      reportedAt: now,
      lastPingAt: now,
      policeRef: policeRef.trim().isEmpty ? 'PENDING-FIR' : policeRef.trim(),
      immobilizeEnabled: false,
      timeline: [
        IncidentEvent(
          timestamp: now,
          title: 'Recovery mode activated',
          detail: note,
          actor: actor,
        ),
      ],
    );
    _incidents.insert(0, inc);
    _addAudit(
      actor: actor,
      action: 'RECOVERY_MODE_FLAGGED',
      category: AuditCategory.recovery,
      target: serial,
      details: 'Incident ${inc.id} opened (Ref: ${inc.policeRef}). $note',
      destructive: true,
    );
    return inc;
  }

  @override
  Future<RecoveryIncident> updateRecoveryIncident({
    required String incidentId,
    RecoveryStatus? status,
    bool? immobilizeEnabled,
    String? note,
    required String actor,
  }) async {
    await _delay();
    final idx = _incidents.indexWhere((i) => i.id == incidentId);
    if (idx < 0) throw Exception('Incident not found');
    final old = _incidents[idx];
    final now = DateTime.now();
    final nextStatus = status ?? old.status;
    final nextImmob = immobilizeEnabled ?? old.immobilizeEnabled;
    final eventTitle = immobilizeEnabled != null
        ? (immobilizeEnabled ? 'Remote immobilize engaged' : 'Remote immobilize released')
        : 'Status updated to ${nextStatus.label}';
    final updated = old.copyWith(
      status: nextStatus,
      immobilizeEnabled: nextImmob,
      lastPingAt: now,
      timeline: [
        ...old.timeline,
        IncidentEvent(
          timestamp: now,
          title: eventTitle,
          detail: (note?.trim().isNotEmpty ?? false) ? note!.trim() : 'Updated by operations console.',
          actor: actor,
        ),
      ],
    );
    _incidents[idx] = updated;
    if (nextStatus == RecoveryStatus.recovered || nextStatus == RecoveryStatus.closed) {
      final bIdx = _batteries.indexWhere((b) => b.serial == old.batterySerial);
      if (bIdx >= 0) {
        _batteries[bIdx] = _batteries[bIdx].copyWith(
          status: BatteryStatus.active,
          recoveryFlagged: false,
        );
      }
    }
    _addAudit(
      actor: actor,
      action: immobilizeEnabled == true ? 'IMMOBILIZE_ENGAGED' : 'RECOVERY_UPDATED',
      category: AuditCategory.recovery,
      target: '${updated.id} (${updated.batterySerial})',
      details: eventTitle,
      destructive: immobilizeEnabled == true,
    );
    return updated;
  }

  @override
  Future<List<BatchFailureStat>> getBatchFailureStats() async {
    await _delay();
    final map = <String, List<BatteryPack>>{};
    for (final b in _batteries) {
      map.putIfAbsent(b.batchId, () => []).add(b);
    }
    final list = map.entries.map((e) {
      final failed = e.value.where((b) => b.status == BatteryStatus.faulty || b.status == BatteryStatus.recalled).length;
      return BatchFailureStat(
        batchId: e.key,
        produced: e.value.length,
        failed: failed,
        chemistry: e.value.first.chemistry,
        mfgQuarter: e.key.substring(3),
      );
    }).toList();
    list.sort((a, b) => a.batchId.compareTo(b.batchId));
    return list;
  }

  @override
  Future<List<RecallCampaign>> getRecalls() async {
    await _delay();
    return List.unmodifiable(_recalls);
  }

  @override
  Future<RecallCampaign> createRecall({
    required String title,
    required String batchId,
    required String reason,
    required AlertSeverity severity,
    required String actor,
  }) async {
    await _delay();
    final affected = _batteries.where((b) => b.batchId == batchId).toList();
    final cities = affected.map((b) => b.city).toSet().toList()..sort();
    final recall = RecallCampaign(
      id: 'RC-2026-${(_recalls.length + 1).toString().padLeft(2, '0')}',
      title: title.trim(),
      batchId: batchId,
      reason: reason.trim(),
      severity: severity,
      createdAt: DateTime.now(),
      targetCount: affected.length,
      completedCount: 0,
      status: RecallStatus.active,
      affectedCities: cities,
    );
    _recalls.insert(0, recall);
    for (var i = 0; i < _batteries.length; i++) {
      if (_batteries[i].batchId == batchId &&
          _batteries[i].status != BatteryStatus.recycled &&
          _batteries[i].status != BatteryStatus.stolen) {
        _batteries[i] = _batteries[i].copyWith(status: BatteryStatus.recalled);
      }
    }
    _addAudit(
      actor: actor,
      action: 'RECALL_CREATED',
      category: AuditCategory.recall,
      target: '${recall.id} ($batchId)',
      details: 'Recalled ${affected.length} packs: $reason',
      destructive: true,
    );
    return recall;
  }

  @override
  Future<RecallCampaign> advanceRecallProgress({
    required String recallId,
    required int delta,
    required String actor,
  }) async {
    await _delay();
    final idx = _recalls.indexWhere((r) => r.id == recallId);
    if (idx < 0) throw Exception('Recall not found');
    final old = _recalls[idx];
    final next = (old.completedCount + delta).clamp(0, old.targetCount);
    final updated = old.copyWith(
      completedCount: next,
      status: next >= old.targetCount ? RecallStatus.completed : RecallStatus.active,
    );
    _recalls[idx] = updated;
    _addAudit(
      actor: actor,
      action: 'RECALL_PROGRESS_UPDATED',
      category: AuditCategory.recall,
      target: updated.id,
      details: 'Marked $next/${updated.targetCount} units serviced.',
    );
    return updated;
  }

  @override
  Future<List<AuditEntry>> getAuditLog() async {
    await _delay();
    return List.unmodifiable(_auditLog);
  }

  @override
  Future<String> exportFleetCsv() async {
    await _delay();
    final buf = StringBuffer();
    buf.writeln('Serial,Batch,Model,Chemistry,Status,SoC%,SoH%,Cycles,Firmware,City,Retailer,PriceINR');
    for (final b in _batteries) {
      buf.writeln(
        '${b.serial},${b.batchId},"${b.model}",${b.chemistry.label},${b.status.label},'
        '${b.socPct},${b.sohPct},${b.chargeCycles},${b.firmwareVersion},"${b.city}","${b.retailerName}",'
        '${b.priceInr.toStringAsFixed(0)}',
      );
    }
    return buf.toString();
  }

  @override
  Future<void> resetDemoData() async {
    simulateError = false;
    _seed();
  }
}
