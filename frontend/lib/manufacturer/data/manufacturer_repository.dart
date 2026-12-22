import '../models/mfg_models.dart';

/// Abstraction over the Manufacturer backend API.
/// Replace [MockManufacturerRepository] with an HTTP implementation once the
/// backend endpoints are ready.
abstract class ManufacturerRepository {
  List<DemoAccount> get demoAccounts;

  Future<DemoAccount?> authenticate(String username, String password);

  Future<DashboardSummary> getDashboardSummary();

  Future<List<BatteryPack>> getBatteries();
  Future<BatteryPack?> getBatteryBySerial(String serial);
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
  });

  Future<List<BatteryAlert>> getAlerts();
  Future<BatteryAlert> updateAlertStatus({
    required String alertId,
    required AlertStatus status,
    String? assignedTo,
    String? resolutionNote,
    required String actor,
  });

  Future<List<Retailer>> getRetailers();
  Future<Retailer> createRetailer({
    required String name,
    required String city,
    required String state,
    required String contactName,
    required String phone,
    required String email,
    required int packsAllocated,
    required String actor,
  });
  Future<Retailer> setRetailerStatus({
    required String retailerId,
    required RetailerStatus status,
    required String reason,
    required String actor,
  });
  Future<Retailer> updateRetailerPermissions({
    required String retailerId,
    required RetailerPermissions permissions,
    required String actor,
  });

  Future<List<WarrantyClaim>> getWarrantyClaims();
  Future<WarrantyClaim> decideClaim({
    required String claimId,
    required ClaimStatus status,
    required String reason,
    required String actor,
  });

  Future<List<FirmwareRelease>> getFirmwareReleases();
  Future<FirmwareRelease> startFirmwareRollout({
    required String version,
    required int stagePct,
    required String actor,
  });
  Future<FirmwareRelease> advanceFirmwareRollout({
    required String version,
    required String actor,
  });
  Future<FirmwareRelease> pauseFirmwareRollout({
    required String version,
    required String actor,
  });

  Future<List<BmsParameter>> getBmsParameters();
  Future<BmsParameter> updateBmsParameter({
    required String key,
    required double value,
    required String actor,
  });

  Future<List<RecoveryIncident>> getRecoveryIncidents();
  Future<RecoveryIncident> flagBatteryStolen({
    required String serial,
    required String policeRef,
    required String note,
    required String actor,
  });
  Future<RecoveryIncident> updateRecoveryIncident({
    required String incidentId,
    RecoveryStatus? status,
    bool? immobilizeEnabled,
    String? note,
    required String actor,
  });

  Future<List<BatchFailureStat>> getBatchFailureStats();
  Future<List<RecallCampaign>> getRecalls();
  Future<RecallCampaign> createRecall({
    required String title,
    required String batchId,
    required String reason,
    required AlertSeverity severity,
    required String actor,
  });
  Future<RecallCampaign> advanceRecallProgress({
    required String recallId,
    required int delta,
    required String actor,
  });

  Future<List<AuditEntry>> getAuditLog();
  Future<String> exportFleetCsv();
  Future<void> resetDemoData();
}
