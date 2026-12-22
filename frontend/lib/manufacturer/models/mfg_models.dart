import 'package:flutter/material.dart';

enum AppRole { user, manufacturer, retailer }

extension AppRoleX on AppRole {
  String get label => switch (this) {
        AppRole.user => 'EV Driver',
        AppRole.manufacturer => 'Manufacturer',
        AppRole.retailer => 'Retailer',
      };
}

class DemoAccount {
  final String username;
  final String password;
  final String displayName;
  final String title;
  final String orgName;
  final String email;
  final AppRole role;

  const DemoAccount({
    required this.username,
    required this.password,
    required this.displayName,
    required this.title,
    required this.orgName,
    required this.email,
    required this.role,
  });
}

enum BatteryStatus {
  inProduction,
  inTransit,
  inStock,
  active,
  charging,
  faulty,
  recalled,
  stolen,
  recycled,
}

extension BatteryStatusX on BatteryStatus {
  String get label => switch (this) {
        BatteryStatus.inProduction => 'In Production',
        BatteryStatus.inTransit => 'In Transit',
        BatteryStatus.inStock => 'In Stock',
        BatteryStatus.active => 'Active',
        BatteryStatus.charging => 'Charging',
        BatteryStatus.faulty => 'Faulty',
        BatteryStatus.recalled => 'Recalled',
        BatteryStatus.stolen => 'Stolen',
        BatteryStatus.recycled => 'Recycled',
      };
}

enum BatteryChemistry { lfp, nmc, lto }

extension BatteryChemistryX on BatteryChemistry {
  String get label => switch (this) {
        BatteryChemistry.lfp => 'LFP',
        BatteryChemistry.nmc => 'NMC',
        BatteryChemistry.lto => 'LTO',
      };
}

enum LifecycleStage {
  production,
  qualityCheck,
  dispatch,
  retail,
  active,
  service,
  recall,
  recycling,
}

extension LifecycleStageX on LifecycleStage {
  String get label => switch (this) {
        LifecycleStage.production => 'Production',
        LifecycleStage.qualityCheck => 'Quality Check',
        LifecycleStage.dispatch => 'Dispatch',
        LifecycleStage.retail => 'Retail',
        LifecycleStage.active => 'Active Use',
        LifecycleStage.service => 'Service',
        LifecycleStage.recall => 'Recall',
        LifecycleStage.recycling => 'Recycling',
      };

  IconData get icon => switch (this) {
        LifecycleStage.production => Icons.precision_manufacturing_rounded,
        LifecycleStage.qualityCheck => Icons.verified_rounded,
        LifecycleStage.dispatch => Icons.local_shipping_rounded,
        LifecycleStage.retail => Icons.storefront_rounded,
        LifecycleStage.active => Icons.electric_bolt_rounded,
        LifecycleStage.service => Icons.build_rounded,
        LifecycleStage.recall => Icons.warning_amber_rounded,
        LifecycleStage.recycling => Icons.recycling_rounded,
      };
}

class LifecycleEvent {
  final LifecycleStage stage;
  final String title;
  final String detail;
  final DateTime timestamp;
  final String actor;
  final String location;

  const LifecycleEvent({
    required this.stage,
    required this.title,
    required this.detail,
    required this.timestamp,
    required this.actor,
    required this.location,
  });
}

class CellReading {
  final int index;
  final double voltageV;
  final double tempC;
  final bool balanced;

  const CellReading({
    required this.index,
    required this.voltageV,
    required this.tempC,
    required this.balanced,
  });
}

enum AlertSeverity { info, warning, critical }

extension AlertSeverityX on AlertSeverity {
  String get label => switch (this) {
        AlertSeverity.info => 'Info',
        AlertSeverity.warning => 'Warning',
        AlertSeverity.critical => 'Critical',
      };
}

enum AlertStatus { open, acknowledged, assigned, resolved }

extension AlertStatusX on AlertStatus {
  String get label => switch (this) {
        AlertStatus.open => 'Open',
        AlertStatus.acknowledged => 'Acknowledged',
        AlertStatus.assigned => 'Assigned',
        AlertStatus.resolved => 'Resolved',
      };
}

class FaultRecord {
  final String code;
  final String title;
  final AlertSeverity severity;
  final DateTime timestamp;
  final bool resolved;
  final String note;

  const FaultRecord({
    required this.code,
    required this.title,
    required this.severity,
    required this.timestamp,
    required this.resolved,
    required this.note,
  });
}

class BatteryPack {
  final String id;
  final String serial;
  final String batchId;
  final String model;
  final BatteryChemistry chemistry;
  final double capacityKwh;
  final double nominalVoltage;
  final BatteryStatus status;
  final int socPct;
  final int sohPct;
  final double currentA;
  final double avgTempC;
  final double maxTempC;
  final int chargeCycles;
  final String firmwareVersion;
  final List<CellReading> cells;
  final List<FaultRecord> faults;
  final String? ownerName;
  final String? ownerPhone;
  final String retailerId;
  final String retailerName;
  final String city;
  final double lat;
  final double lng;
  final DateTime warrantyExpiry;
  final DateTime manufacturedAt;
  final DateTime lastSeenAt;
  final double priceInr;
  final List<LifecycleEvent> lifecycle;
  final bool recoveryFlagged;

  const BatteryPack({
    required this.id,
    required this.serial,
    required this.batchId,
    required this.model,
    required this.chemistry,
    required this.capacityKwh,
    required this.nominalVoltage,
    required this.status,
    required this.socPct,
    required this.sohPct,
    required this.currentA,
    required this.avgTempC,
    required this.maxTempC,
    required this.chargeCycles,
    required this.firmwareVersion,
    required this.cells,
    required this.faults,
    required this.ownerName,
    required this.ownerPhone,
    required this.retailerId,
    required this.retailerName,
    required this.city,
    required this.lat,
    required this.lng,
    required this.warrantyExpiry,
    required this.manufacturedAt,
    required this.lastSeenAt,
    required this.priceInr,
    required this.lifecycle,
    this.recoveryFlagged = false,
  });

  bool get warrantyActive => warrantyExpiry.isAfter(DateTime.now());

  BatteryPack copyWith({
    BatteryStatus? status,
    String? firmwareVersion,
    bool? recoveryFlagged,
    List<LifecycleEvent>? lifecycle,
    DateTime? lastSeenAt,
  }) {
    return BatteryPack(
      id: id,
      serial: serial,
      batchId: batchId,
      model: model,
      chemistry: chemistry,
      capacityKwh: capacityKwh,
      nominalVoltage: nominalVoltage,
      status: status ?? this.status,
      socPct: socPct,
      sohPct: sohPct,
      currentA: currentA,
      avgTempC: avgTempC,
      maxTempC: maxTempC,
      chargeCycles: chargeCycles,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      cells: cells,
      faults: faults,
      ownerName: ownerName,
      ownerPhone: ownerPhone,
      retailerId: retailerId,
      retailerName: retailerName,
      city: city,
      lat: lat,
      lng: lng,
      warrantyExpiry: warrantyExpiry,
      manufacturedAt: manufacturedAt,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      priceInr: priceInr,
      lifecycle: lifecycle ?? this.lifecycle,
      recoveryFlagged: recoveryFlagged ?? this.recoveryFlagged,
    );
  }
}

class BatteryAlert {
  final String id;
  final String batterySerial;
  final String title;
  final String message;
  final AlertSeverity severity;
  final AlertStatus status;
  final String city;
  final String? assignedTo;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? resolutionNote;

  const BatteryAlert({
    required this.id,
    required this.batterySerial,
    required this.title,
    required this.message,
    required this.severity,
    required this.status,
    required this.city,
    this.assignedTo,
    required this.createdAt,
    required this.updatedAt,
    this.resolutionNote,
  });

  BatteryAlert copyWith({
    AlertStatus? status,
    String? assignedTo,
    DateTime? updatedAt,
    String? resolutionNote,
  }) {
    return BatteryAlert(
      id: id,
      batterySerial: batterySerial,
      title: title,
      message: message,
      severity: severity,
      status: status ?? this.status,
      city: city,
      assignedTo: assignedTo ?? this.assignedTo,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      resolutionNote: resolutionNote ?? this.resolutionNote,
    );
  }
}

enum RetailerStatus { active, suspended, onboarding }

extension RetailerStatusX on RetailerStatus {
  String get label => switch (this) {
        RetailerStatus.active => 'Active',
        RetailerStatus.suspended => 'Suspended',
        RetailerStatus.onboarding => 'Onboarding',
      };
}

class RetailerPermissions {
  final bool canSell;
  final bool canSwap;
  final bool canSubmitWarranty;
  final bool canViewTelemetry;
  final bool canInitiateRecall;

  const RetailerPermissions({
    this.canSell = true,
    this.canSwap = true,
    this.canSubmitWarranty = true,
    this.canViewTelemetry = true,
    this.canInitiateRecall = false,
  });

  RetailerPermissions copyWith({
    bool? canSell,
    bool? canSwap,
    bool? canSubmitWarranty,
    bool? canViewTelemetry,
    bool? canInitiateRecall,
  }) {
    return RetailerPermissions(
      canSell: canSell ?? this.canSell,
      canSwap: canSwap ?? this.canSwap,
      canSubmitWarranty: canSubmitWarranty ?? this.canSubmitWarranty,
      canViewTelemetry: canViewTelemetry ?? this.canViewTelemetry,
      canInitiateRecall: canInitiateRecall ?? this.canInitiateRecall,
    );
  }
}

class Retailer {
  final String id;
  final String name;
  final String city;
  final String state;
  final String contactName;
  final String phone;
  final String email;
  final RetailerStatus status;
  final RetailerPermissions permissions;
  final int packsAllocated;
  final int packsSold;
  final int packsActive;
  final int openClaims;
  final double revenueInr;
  final double avgRating;
  final DateTime joinedAt;
  final double lat;
  final double lng;

  const Retailer({
    required this.id,
    required this.name,
    required this.city,
    required this.state,
    required this.contactName,
    required this.phone,
    required this.email,
    required this.status,
    required this.permissions,
    required this.packsAllocated,
    required this.packsSold,
    required this.packsActive,
    required this.openClaims,
    required this.revenueInr,
    required this.avgRating,
    required this.joinedAt,
    required this.lat,
    required this.lng,
  });

  Retailer copyWith({
    RetailerStatus? status,
    RetailerPermissions? permissions,
    int? packsAllocated,
    int? openClaims,
  }) {
    return Retailer(
      id: id,
      name: name,
      city: city,
      state: state,
      contactName: contactName,
      phone: phone,
      email: email,
      status: status ?? this.status,
      permissions: permissions ?? this.permissions,
      packsAllocated: packsAllocated ?? this.packsAllocated,
      packsSold: packsSold,
      packsActive: packsActive,
      openClaims: openClaims ?? this.openClaims,
      revenueInr: revenueInr,
      avgRating: avgRating,
      joinedAt: joinedAt,
      lat: lat,
      lng: lng,
    );
  }
}

enum ClaimStatus { pending, underReview, approved, rejected }

extension ClaimStatusX on ClaimStatus {
  String get label => switch (this) {
        ClaimStatus.pending => 'Pending',
        ClaimStatus.underReview => 'Under Review',
        ClaimStatus.approved => 'Approved',
        ClaimStatus.rejected => 'Rejected',
      };
}

class EvidenceItem {
  final String title;
  final String type; // telemetry, photo, invoice, log
  final String summary;

  const EvidenceItem({
    required this.title,
    required this.type,
    required this.summary,
  });
}

class WarrantyClaim {
  final String id;
  final String batterySerial;
  final String batchId;
  final String retailerId;
  final String retailerName;
  final String customerName;
  final String issueTitle;
  final String description;
  final double estimatedCostInr;
  final ClaimStatus status;
  final DateTime submittedAt;
  final List<EvidenceItem> evidence;
  final String? decisionReason;
  final String? decidedBy;
  final DateTime? decidedAt;

  const WarrantyClaim({
    required this.id,
    required this.batterySerial,
    required this.batchId,
    required this.retailerId,
    required this.retailerName,
    required this.customerName,
    required this.issueTitle,
    required this.description,
    required this.estimatedCostInr,
    required this.status,
    required this.submittedAt,
    required this.evidence,
    this.decisionReason,
    this.decidedBy,
    this.decidedAt,
  });

  WarrantyClaim copyWith({
    ClaimStatus? status,
    String? decisionReason,
    String? decidedBy,
    DateTime? decidedAt,
  }) {
    return WarrantyClaim(
      id: id,
      batterySerial: batterySerial,
      batchId: batchId,
      retailerId: retailerId,
      retailerName: retailerName,
      customerName: customerName,
      issueTitle: issueTitle,
      description: description,
      estimatedCostInr: estimatedCostInr,
      status: status ?? this.status,
      submittedAt: submittedAt,
      evidence: evidence,
      decisionReason: decisionReason ?? this.decisionReason,
      decidedBy: decidedBy ?? this.decidedBy,
      decidedAt: decidedAt ?? this.decidedAt,
    );
  }
}

enum RolloutStatus { draft, rollingOut, paused, completed }

extension RolloutStatusX on RolloutStatus {
  String get label => switch (this) {
        RolloutStatus.draft => 'Draft',
        RolloutStatus.rollingOut => 'Rolling Out',
        RolloutStatus.paused => 'Paused',
        RolloutStatus.completed => 'Completed',
      };
}

class FirmwareRelease {
  final String version;
  final DateTime releaseDate;
  final String notes;
  final List<BatteryChemistry> compatibleChemistries;
  final bool isMandatory;
  final int targetCount;
  final int rolledOutCount;
  final int failedCount;
  final RolloutStatus status;

  const FirmwareRelease({
    required this.version,
    required this.releaseDate,
    required this.notes,
    required this.compatibleChemistries,
    required this.isMandatory,
    required this.targetCount,
    required this.rolledOutCount,
    required this.failedCount,
    required this.status,
  });

  double get progress => targetCount == 0 ? 0 : (rolledOutCount / targetCount).clamp(0, 1);

  FirmwareRelease copyWith({
    int? targetCount,
    int? rolledOutCount,
    int? failedCount,
    RolloutStatus? status,
  }) {
    return FirmwareRelease(
      version: version,
      releaseDate: releaseDate,
      notes: notes,
      compatibleChemistries: compatibleChemistries,
      isMandatory: isMandatory,
      targetCount: targetCount ?? this.targetCount,
      rolledOutCount: rolledOutCount ?? this.rolledOutCount,
      failedCount: failedCount ?? this.failedCount,
      status: status ?? this.status,
    );
  }
}

class BmsParameter {
  final String key;
  final String label;
  final String unit;
  final String description;
  final double value;
  final double defaultValue;
  final double minSafe;
  final double maxSafe;
  final double step;
  final bool isCritical;

  const BmsParameter({
    required this.key,
    required this.label,
    required this.unit,
    required this.description,
    required this.value,
    required this.defaultValue,
    required this.minSafe,
    required this.maxSafe,
    required this.step,
    this.isCritical = false,
  });

  BmsParameter copyWith({double? value}) {
    return BmsParameter(
      key: key,
      label: label,
      unit: unit,
      description: description,
      value: value ?? this.value,
      defaultValue: defaultValue,
      minSafe: minSafe,
      maxSafe: maxSafe,
      step: step,
      isCritical: isCritical,
    );
  }
}

enum RecoveryStatus { flagged, tracking, immobilized, recovered, closed }

extension RecoveryStatusX on RecoveryStatus {
  String get label => switch (this) {
        RecoveryStatus.flagged => 'Flagged',
        RecoveryStatus.tracking => 'Tracking',
        RecoveryStatus.immobilized => 'Immobilized',
        RecoveryStatus.recovered => 'Recovered',
        RecoveryStatus.closed => 'Closed',
      };
}

class IncidentEvent {
  final DateTime timestamp;
  final String title;
  final String detail;
  final String actor;

  const IncidentEvent({
    required this.timestamp,
    required this.title,
    required this.detail,
    required this.actor,
  });
}

class RecoveryIncident {
  final String id;
  final String batterySerial;
  final String ownerName;
  final String city;
  final double lat;
  final double lng;
  final RecoveryStatus status;
  final DateTime reportedAt;
  final DateTime lastPingAt;
  final String policeRef;
  final bool immobilizeEnabled;
  final List<IncidentEvent> timeline;

  const RecoveryIncident({
    required this.id,
    required this.batterySerial,
    required this.ownerName,
    required this.city,
    required this.lat,
    required this.lng,
    required this.status,
    required this.reportedAt,
    required this.lastPingAt,
    required this.policeRef,
    required this.immobilizeEnabled,
    required this.timeline,
  });

  RecoveryIncident copyWith({
    RecoveryStatus? status,
    bool? immobilizeEnabled,
    DateTime? lastPingAt,
    List<IncidentEvent>? timeline,
  }) {
    return RecoveryIncident(
      id: id,
      batterySerial: batterySerial,
      ownerName: ownerName,
      city: city,
      lat: lat,
      lng: lng,
      status: status ?? this.status,
      reportedAt: reportedAt,
      lastPingAt: lastPingAt ?? this.lastPingAt,
      policeRef: policeRef,
      immobilizeEnabled: immobilizeEnabled ?? this.immobilizeEnabled,
      timeline: timeline ?? this.timeline,
    );
  }
}

enum RecallStatus { active, completed, paused }

extension RecallStatusX on RecallStatus {
  String get label => switch (this) {
        RecallStatus.active => 'Active',
        RecallStatus.completed => 'Completed',
        RecallStatus.paused => 'Paused',
      };
}

class RecallCampaign {
  final String id;
  final String title;
  final String batchId;
  final String reason;
  final AlertSeverity severity;
  final DateTime createdAt;
  final int targetCount;
  final int completedCount;
  final RecallStatus status;
  final List<String> affectedCities;

  const RecallCampaign({
    required this.id,
    required this.title,
    required this.batchId,
    required this.reason,
    required this.severity,
    required this.createdAt,
    required this.targetCount,
    required this.completedCount,
    required this.status,
    required this.affectedCities,
  });

  double get progress => targetCount == 0 ? 0 : (completedCount / targetCount).clamp(0, 1);

  RecallCampaign copyWith({
    int? completedCount,
    RecallStatus? status,
  }) {
    return RecallCampaign(
      id: id,
      title: title,
      batchId: batchId,
      reason: reason,
      severity: severity,
      createdAt: createdAt,
      targetCount: targetCount,
      completedCount: completedCount ?? this.completedCount,
      status: status ?? this.status,
      affectedCities: affectedCities,
    );
  }
}

enum AuditCategory {
  auth,
  battery,
  alert,
  retailer,
  warranty,
  firmware,
  bms,
  recovery,
  recall,
  system,
}

extension AuditCategoryX on AuditCategory {
  String get label => switch (this) {
        AuditCategory.auth => 'Auth',
        AuditCategory.battery => 'Battery',
        AuditCategory.alert => 'Alert',
        AuditCategory.retailer => 'Retailer',
        AuditCategory.warranty => 'Warranty',
        AuditCategory.firmware => 'Firmware',
        AuditCategory.bms => 'BMS',
        AuditCategory.recovery => 'Recovery',
        AuditCategory.recall => 'Recall',
        AuditCategory.system => 'System',
      };
}

class AuditEntry {
  final String id;
  final DateTime timestamp;
  final String actor;
  final String action;
  final AuditCategory category;
  final String target;
  final String details;
  final bool destructive;

  const AuditEntry({
    required this.id,
    required this.timestamp,
    required this.actor,
    required this.action,
    required this.category,
    required this.target,
    required this.details,
    this.destructive = false,
  });
}

class BatchFailureStat {
  final String batchId;
  final int produced;
  final int failed;
  final BatteryChemistry chemistry;
  final String mfgQuarter;

  const BatchFailureStat({
    required this.batchId,
    required this.produced,
    required this.failed,
    required this.chemistry,
    required this.mfgQuarter,
  });

  double get failureRatePct => produced == 0 ? 0 : (failed / produced) * 100;
}

class FaultTrendPoint {
  final String label;
  final int critical;
  final int warning;
  final int info;

  const FaultTrendPoint({
    required this.label,
    required this.critical,
    required this.warning,
    required this.info,
  });
}

class DashboardSummary {
  final int produced;
  final int sold;
  final int active;
  final int faulty;
  final int recalled;
  final int stolen;
  final double avgSoh;
  final double fleetRevenueInr;
  final int openCriticalAlerts;
  final int pendingClaims;
  final Map<String, int> healthBuckets;
  final List<FaultTrendPoint> faultTrend;
  final List<BatteryAlert> recentCriticalAlerts;

  const DashboardSummary({
    required this.produced,
    required this.sold,
    required this.active,
    required this.faulty,
    required this.recalled,
    required this.stolen,
    required this.avgSoh,
    required this.fleetRevenueInr,
    required this.openCriticalAlerts,
    required this.pendingClaims,
    required this.healthBuckets,
    required this.faultTrend,
    required this.recentCriticalAlerts,
  });
}
