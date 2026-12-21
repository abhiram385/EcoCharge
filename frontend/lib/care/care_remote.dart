import '../services/api_service.dart';
import 'care_models.dart';

/// The server copy of Care tickets, and the service desks they can be sent to.
class CareRemote {
  final ApiService _api = ApiService();

  Future<List<ServiceTicket>> tickets() async {
    final data = await _api.getJson('/api/care/tickets');
    return [for (final t in data['tickets'] as List) ServiceTicket.fromJson(t as Map<String, dynamic>)];
  }

  /// Safe to send again: the phone's ticket id identifies it.
  Future<void> save(ServiceTicket ticket, {String? alertGrade, String? deskId}) =>
      _api.send('PUT', '/api/care/tickets/${ticket.id}', body: {
        'vehicleId': ticket.vehicleId,
        'description': ticket.description,
        'closed': ticket.closed,
        if (alertGrade != null) 'alertGrade': alertGrade,
        if (deskId != null || ticket.deskId != null) 'deskId': deskId ?? ticket.deskId,
      });

  /// {desks: [...], consents: [{vehicleId, deskId}]}
  Future<({List<dynamic> desks, Set<String> consents})> desks() async {
    final desks = (await _api.getJson('/api/care/desks'))['desks'] as List;
    final mine = await _api.getJson('/api/care/tickets');
    return (
      desks: desks,
      consents: {for (final c in mine['consents'] as List) '${c['vehicleId']}|${c['deskId']}'},
    );
  }

  Future<void> consent(String vehicleId, String deskId, bool granted) =>
      _api.send('PUT', '/api/care/consents', body: {'vehicleId': vehicleId, 'deskId': deskId, 'granted': granted});
}
