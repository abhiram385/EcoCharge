import 'package:flutter/foundation.dart';
import 'partner_api.dart';

/// One organisation the signed-in person belongs to (or is invited to).
class Membership {
  final String id;
  final String orgId;
  final String orgName;
  final String orgStatus;
  final String? orgStatusReason;
  final String role;
  final String status; // invited | active
  final Set<String> can;

  Membership.fromJson(Map<String, dynamic> json)
      : id = json['id'],
        orgId = json['orgId'],
        orgName = json['orgName'],
        orgStatus = json['orgStatus'],
        orgStatusReason = json['orgStatusReason'],
        role = json['role'],
        status = json['status'],
        can = Set<String>.from(json['can'] ?? const []);

  String get roleLabel => role == 'retailer' ? 'Owner' : 'Outlet manager';
}

/// What the partner side knows about the signed-in person. `can` only decides
/// what is shown; the server checks every request again.
class PartnerProvider extends ChangeNotifier {
  final PartnerApi _api = PartnerApi();

  List<Membership> memberships = [];
  bool isAdmin = false;
  bool isManufacturer = false;
  bool loaded = false;
  String? error;
  String? _selectedOrgId;

  List<Membership> get active => memberships.where((m) => m.status == 'active').toList();
  List<Membership> get invites => memberships.where((m) => m.status == 'invited').toList();

  Membership? get current {
    final list = active;
    if (list.isEmpty) return null;
    return list.firstWhere((m) => m.orgId == _selectedOrgId, orElse: () => list.first);
  }

  bool can(String action) => current?.can.contains(action) ?? false;

  void select(String orgId) {
    _selectedOrgId = orgId;
    notifyListeners();
  }

  Future<void> load() async {
    try {
      final data = await _api.get('/me');
      memberships = (data['memberships'] as List)
          .map((m) => Membership.fromJson(m as Map<String, dynamic>))
          .toList();
      isAdmin = data['isAdmin'] == true;
      isManufacturer = data['isManufacturer'] == true;
      error = null;
    } catch (e) {
      error = e.toString();
    }
    loaded = true;
    notifyListeners();
  }

  void reset() {
    memberships = [];
    isAdmin = false;
    isManufacturer = false;
    loaded = false;
    error = null;
    _selectedOrgId = null;
    notifyListeners();
  }
}
