/// Battery care, taken from the VoltLink design. There is no BMS hardware yet,
/// so health, temperature, warranty and past repairs are demo values.
library;

enum AlertGrade {
  advice('Advice', 'Charge is running low',
      'Plan a charge or a battery swap before your next long trip.'),
  serviceSoon('Service soon', 'Cell balance is drifting',
      'The car is fine to drive. Book a service check in the next few weeks.'),
  stopSafely('Stop safely', 'Battery is overheating',
      'Pull over somewhere safe, switch off, get out and keep away from the vehicle.');

  const AlertGrade(this.label, this.title, this.action);

  final String label;
  final String title;
  final String action;
}

class BatteryAlert {
  final String id;
  final String vehicleId;
  final AlertGrade grade;
  final DateTime raisedAt;
  final bool acknowledged;
  final String? ticketId;

  const BatteryAlert({
    required this.id,
    required this.vehicleId,
    required this.grade,
    required this.raisedAt,
    this.acknowledged = false,
    this.ticketId,
  });

  BatteryAlert copyWith({bool? acknowledged, String? ticketId}) => BatteryAlert(
        id: id,
        vehicleId: vehicleId,
        grade: grade,
        raisedAt: raisedAt,
        acknowledged: acknowledged ?? this.acknowledged,
        ticketId: ticketId ?? this.ticketId,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'vehicleId': vehicleId,
        'grade': grade.name,
        'raisedAt': raisedAt.toIso8601String(),
        'acknowledged': acknowledged,
        'ticketId': ticketId,
      };

  factory BatteryAlert.fromJson(Map<String, dynamic> json) => BatteryAlert(
        id: json['id'] as String,
        vehicleId: json['vehicleId'] as String,
        grade: AlertGrade.values.byName(json['grade'] as String),
        raisedAt: DateTime.parse(json['raisedAt'] as String),
        acknowledged: json['acknowledged'] as bool? ?? false,
        ticketId: json['ticketId'] as String?,
      );
}

class ServiceTicket {
  final String id;
  final String vehicleId;
  final String description;
  final DateTime openedAt;
  final bool closed;

  /// The service desk it was sent to, and what the desk said. Null until sent.
  final String? deskId;
  final String? deskNote;
  final bool inProgress;

  const ServiceTicket({
    required this.id,
    required this.vehicleId,
    required this.description,
    required this.openedAt,
    this.closed = false,
    this.deskId,
    this.deskNote,
    this.inProgress = false,
  });

  ServiceTicket close() => ServiceTicket(
        id: id,
        vehicleId: vehicleId,
        description: description,
        openedAt: openedAt,
        closed: true,
        deskId: deskId,
        deskNote: deskNote,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'vehicleId': vehicleId,
        'description': description,
        'openedAt': openedAt.toIso8601String(),
        'closed': closed,
        'deskId': deskId,
        'deskNote': deskNote,
        'status': closed ? 'closed' : (inProgress ? 'in_progress' : 'open'),
      };

  factory ServiceTicket.fromJson(Map<String, dynamic> json) => ServiceTicket(
        id: json['id'] as String,
        vehicleId: json['vehicleId'] as String,
        description: json['description'] as String,
        openedAt: DateTime.parse(json['openedAt'] as String),
        closed: json['closed'] as bool? ?? json['status'] == 'closed',
        deskId: json['deskId'] as String?,
        deskNote: json['deskNote'] as String?,
        inProgress: json['status'] == 'in_progress',
      );
}

/// Demo health figures. Derived from the vehicle id so a vehicle shows the same
/// numbers every time.
class DemoHealth {
  final int healthPct;
  final int temperatureC;
  final int warrantyYearsLeft;

  const DemoHealth._(this.healthPct, this.temperatureC, this.warrantyYearsLeft);

  factory DemoHealth.forVehicle(String vehicleId) {
    final seed = vehicleId.codeUnits.fold<int>(0, (sum, c) => (sum * 31 + c) & 0x7fffffff);
    return DemoHealth._(88 + seed % 11, 27 + seed % 8, 3 + seed % 5);
  }
}

const demoRepairHistory = <(String, String)>[
  ('Annual battery check', 'No faults found'),
  ('BMS firmware update', 'Installed by dealer'),
];
