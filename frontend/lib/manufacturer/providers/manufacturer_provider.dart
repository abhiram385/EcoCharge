import 'package:flutter/foundation.dart';
import '../data/manufacturer_repository.dart';
import '../data/mock_manufacturer_repository.dart';
import '../models/mfg_models.dart';

class ManufacturerProvider extends ChangeNotifier {
  final ManufacturerRepository _repo;

  ManufacturerProvider({ManufacturerRepository? repository})
      : _repo = repository ?? MockManufacturerRepository();

  ManufacturerRepository get repository => _repo;
  List<DemoAccount> get demoAccounts => _repo.demoAccounts;

  DemoAccount? currentAccount;
  bool authLoading = false;
  String? authError;

  DashboardSummary? dashboard;
  List<BatteryPack> batteries = [];
  List<BatteryAlert> alerts = [];
  List<Retailer> retailers = [];
  List<WarrantyClaim> claims = [];
  List<FirmwareRelease> firmware = [];
  List<BmsParameter> bmsParams = [];
  List<RecoveryIncident> incidents = [];
  List<BatchFailureStat> batchStats = [];
  List<RecallCampaign> recalls = [];
  List<AuditEntry> auditLog = [];

  bool isLoading = false;
  String? error;

  String get _actor => currentAccount?.displayName ?? 'Manufacturer Admin';

  bool get simulateError => _repo is MockManufacturerRepository ? _repo.simulateError : false;
  set simulateError(bool value) {
    if (_repo is MockManufacturerRepository) {
      _repo.simulateError = value;
      notifyListeners();
    }
  }

  int get simulatedLatencyMs => _repo is MockManufacturerRepository ? _repo.simulatedLatencyMs : 0;
  set simulatedLatencyMs(int value) {
    if (_repo is MockManufacturerRepository) {
      _repo.simulatedLatencyMs = value;
      notifyListeners();
    }
  }

  Future<DemoAccount?> signIn(String username, String password) async {
    authLoading = true;
    authError = null;
    notifyListeners();
    try {
      final acct = await _repo.authenticate(username, password);
      if (acct == null) {
        authError = 'Invalid demo username or password.';
      } else {
        currentAccount = acct;
      }
      return acct;
    } catch (e) {
      authError = e.toString().replaceFirst('Exception: ', '');
      return null;
    } finally {
      authLoading = false;
      notifyListeners();
    }
  }

  void signOut() {
    currentAccount = null;
    dashboard = null;
    error = null;
    notifyListeners();
  }

  Future<void> loadAll() async {
    isLoading = true;
    error = null;
    notifyListeners();
    try {
      final results = await Future.wait<dynamic>([
        _repo.getDashboardSummary(),
        _repo.getBatteries(),
        _repo.getAlerts(),
        _repo.getRetailers(),
        _repo.getWarrantyClaims(),
        _repo.getFirmwareReleases(),
        _repo.getBmsParameters(),
        _repo.getRecoveryIncidents(),
        _repo.getBatchFailureStats(),
        _repo.getRecalls(),
        _repo.getAuditLog(),
      ]);
      dashboard = results[0] as DashboardSummary;
      batteries = results[1] as List<BatteryPack>;
      alerts = results[2] as List<BatteryAlert>;
      retailers = results[3] as List<Retailer>;
      claims = results[4] as List<WarrantyClaim>;
      firmware = results[5] as List<FirmwareRelease>;
      bmsParams = results[6] as List<BmsParameter>;
      incidents = results[7] as List<RecoveryIncident>;
      batchStats = results[8] as List<BatchFailureStat>;
      recalls = results[9] as List<RecallCampaign>;
      auditLog = results[10] as List<AuditEntry>;
    } catch (e) {
      error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _refreshCore() async {
    dashboard = await _repo.getDashboardSummary();
    auditLog = await _repo.getAuditLog();
    notifyListeners();
  }

  Future<BatteryPack> registerBattery({
    required String serial,
    required String batchId,
    required String model,
    required BatteryChemistry chemistry,
    required double capacityKwh,
    required double nominalVoltage,
    required String retailerId,
    required double priceInr,
  }) async {
    final pack = await _repo.registerBattery(
      serial: serial,
      batchId: batchId,
      model: model,
      chemistry: chemistry,
      capacityKwh: capacityKwh,
      nominalVoltage: nominalVoltage,
      retailerId: retailerId,
      priceInr: priceInr,
      actor: _actor,
    );
    batteries = await _repo.getBatteries();
    retailers = await _repo.getRetailers();
    batchStats = await _repo.getBatchFailureStats();
    await _refreshCore();
    return pack;
  }

  Future<void> updateAlertStatus({
    required String alertId,
    required AlertStatus status,
    String? assignedTo,
    String? resolutionNote,
  }) async {
    await _repo.updateAlertStatus(
      alertId: alertId,
      status: status,
      assignedTo: assignedTo,
      resolutionNote: resolutionNote,
      actor: _actor,
    );
    alerts = await _repo.getAlerts();
    await _refreshCore();
  }

  Future<void> createRetailer({
    required String name,
    required String city,
    required String state,
    required String contactName,
    required String phone,
    required String email,
    required int packsAllocated,
  }) async {
    await _repo.createRetailer(
      name: name,
      city: city,
      state: state,
      contactName: contactName,
      phone: phone,
      email: email,
      packsAllocated: packsAllocated,
      actor: _actor,
    );
    retailers = await _repo.getRetailers();
    await _refreshCore();
  }

  Future<void> setRetailerStatus({
    required String retailerId,
    required RetailerStatus status,
    required String reason,
  }) async {
    await _repo.setRetailerStatus(
      retailerId: retailerId,
      status: status,
      reason: reason,
      actor: _actor,
    );
    retailers = await _repo.getRetailers();
    await _refreshCore();
  }

  Future<void> updateRetailerPermissions({
    required String retailerId,
    required RetailerPermissions permissions,
  }) async {
    await _repo.updateRetailerPermissions(
      retailerId: retailerId,
      permissions: permissions,
      actor: _actor,
    );
    retailers = await _repo.getRetailers();
    await _refreshCore();
  }

  Future<void> decideClaim({
    required String claimId,
    required ClaimStatus status,
    required String reason,
  }) async {
    await _repo.decideClaim(
      claimId: claimId,
      status: status,
      reason: reason,
      actor: _actor,
    );
    claims = await _repo.getWarrantyClaims();
    retailers = await _repo.getRetailers();
    await _refreshCore();
  }

  Future<void> startFirmwareRollout(String version, int stagePct) async {
    await _repo.startFirmwareRollout(version: version, stagePct: stagePct, actor: _actor);
    firmware = await _repo.getFirmwareReleases();
    await _refreshCore();
  }

  Future<void> advanceFirmwareRollout(String version) async {
    await _repo.advanceFirmwareRollout(version: version, actor: _actor);
    firmware = await _repo.getFirmwareReleases();
    await _refreshCore();
  }

  Future<void> pauseFirmwareRollout(String version) async {
    await _repo.pauseFirmwareRollout(version: version, actor: _actor);
    firmware = await _repo.getFirmwareReleases();
    await _refreshCore();
  }

  Future<void> updateBmsParameter(String key, double value) async {
    await _repo.updateBmsParameter(key: key, value: value, actor: _actor);
    bmsParams = await _repo.getBmsParameters();
    await _refreshCore();
  }

  Future<void> flagBatteryStolen({
    required String serial,
    required String policeRef,
    required String note,
  }) async {
    await _repo.flagBatteryStolen(serial: serial, policeRef: policeRef, note: note, actor: _actor);
    batteries = await _repo.getBatteries();
    incidents = await _repo.getRecoveryIncidents();
    await _refreshCore();
  }

  Future<void> updateRecoveryIncident({
    required String incidentId,
    RecoveryStatus? status,
    bool? immobilizeEnabled,
    String? note,
  }) async {
    await _repo.updateRecoveryIncident(
      incidentId: incidentId,
      status: status,
      immobilizeEnabled: immobilizeEnabled,
      note: note,
      actor: _actor,
    );
    batteries = await _repo.getBatteries();
    incidents = await _repo.getRecoveryIncidents();
    await _refreshCore();
  }

  Future<void> createRecall({
    required String title,
    required String batchId,
    required String reason,
    required AlertSeverity severity,
  }) async {
    await _repo.createRecall(
      title: title,
      batchId: batchId,
      reason: reason,
      severity: severity,
      actor: _actor,
    );
    batteries = await _repo.getBatteries();
    recalls = await _repo.getRecalls();
    batchStats = await _repo.getBatchFailureStats();
    await _refreshCore();
  }

  Future<void> advanceRecallProgress(String recallId, {int delta = 5}) async {
    await _repo.advanceRecallProgress(recallId: recallId, delta: delta, actor: _actor);
    recalls = await _repo.getRecalls();
    await _refreshCore();
  }

  Future<String> exportFleetCsv() => _repo.exportFleetCsv();

  Future<void> resetDemoData() async {
    await _repo.resetDemoData();
    await loadAll();
  }
}
