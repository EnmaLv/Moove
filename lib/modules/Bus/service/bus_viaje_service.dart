import '../../../services/api_service.dart';
import '../model/bus_viaje_model.dart';

class BusViajeService {
  static Future<List<BusViaje>> getViajesHoy() async {
    final res = await ApiService.get('/viajes/hoy');
    if (res['success'] == true && res['data'] is List) {
      return (res['data'] as List)
          .whereType<Map>()
          .map((j) => BusViaje.fromJson(Map<String, dynamic>.from(j)))
          .toList();
    }
    throw Exception(res['message'] ?? 'Error al obtener los viajes.');
  }
}