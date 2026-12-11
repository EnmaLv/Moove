import '../model/bus_vehicle_model.dart';
import '../model/bus_model.dart';
import '../model/bus_fuel_type_model.dart';
import '../utils/json_parse.dart';
import '../../../services/api_service.dart';

class BusVehiculoService {
  static const _base = '/vehiculos';

  static Future<List<BusVehiculo>> getAll() async {
    final all = <BusVehiculo>[];
    int page = 1;
    int lastPage = 1;
    const maxPages = 50;

    do {
      final res = await ApiService.get('$_base?per_page=100&page=$page');
      if (res['success'] != true) {
        throw Exception(res['message'] ?? 'Error al cargar vehículos.');
      }

      final rawData = res['data'];
      if (rawData is List) {
        all.addAll(
          rawData.whereType<Map>().map(
            (j) => BusVehiculo.fromJson(JsonParse.asMap(j)),
          ),
        );
        break;
      }

      if (rawData is Map) {
        final pageMap = JsonParse.asMap(rawData);
        final items = pageMap['data'];
        if (items is List) {
          all.addAll(
            items.whereType<Map>().map(
              (j) => BusVehiculo.fromJson(JsonParse.asMap(j)),
            ),
          );
        }
        final meta = JsonParse.asMap(pageMap['meta']);
        lastPage = JsonParse.toInt(
          pageMap['last_page'] ?? meta['last_page'],
          fallback: 1,
        );
        page++;
      } else {
        break;
      }
    } while (page <= lastPage && page <= maxPages);

    return all;
  }

  static Future<List<BusModelo>> getModelos() async {
    final res = await ApiService.get('/modelos?estado=1');
    if (res['success'] == true && res['data'] is List) {
      return (res['data'] as List)
          .whereType<Map>()
          .map((j) => BusModelo.fromJson(JsonParse.asMap(j)))
          .toList();
    }
    throw Exception(res['message'] ?? 'Error al cargar catálogo de modelos.');
  }

  static Future<List<BusTipoCombustible>> getCombustibles() async {
    final res = await ApiService.get('/combustibles?estado=1');
    if (res['success'] == true && res['data'] is List) {
      return (res['data'] as List)
          .whereType<Map>()
          .map((j) => BusTipoCombustible.fromJson(JsonParse.asMap(j)))
          .toList();
    }
    throw Exception(res['message'] ?? 'Error al cargar catálogo de combustibles.');
  }

  static Future<List<Map<String, dynamic>>> getSedes() async {
    try {
      final res = await ApiService.get('/sedes');
      if (res['success'] == true && res['data'] is List) {
        final parsed = (res['data'] as List)
            .whereType<Map>()
            .map((raw) {
              final m = JsonParse.asMap(raw);
              final id = JsonParse.toIntOrNull(m['id'] ?? m['id_sed']);
              final nombre = (m['nombre'] ?? m['nombre_sed'] ?? '').toString();
              if (id == null || nombre.isEmpty) return null;
              return <String, dynamic>{'id': id, 'nombre': nombre};
            })
            .whereType<Map<String, dynamic>>()
            .toList();
        if (parsed.isNotEmpty) return parsed;
      }
    } catch (_) {
      return [
        {'id': 1, 'nombre': 'Sede Central'},
      ];
    }
    return [
      {'id': 1, 'nombre': 'Sede Central'},
    ];
  }

  static Future<BusVehiculo> create(Map<String, dynamic> datos) async {
    final res = await ApiService.post(_base, datos);
    if (res['success'] == true && res['data'] is Map) {
      return BusVehiculo.fromJson(JsonParse.asMap(res['data']));
    }
    throw Exception(res['message'] ?? 'Error al registrar vehículo.');
  }

  static Future<BusVehiculo> update(int id, Map<String, dynamic> datos) async {
    final res = await ApiService.put('$_base/$id', datos);
    if (res['success'] == true && res['data'] is Map) {
      return BusVehiculo.fromJson(JsonParse.asMap(res['data']));
    }
    throw Exception(res['message'] ?? 'Error al actualizar vehículo.');
  }

  static Future<void> toggle(int id) async {
    final res = await ApiService.patch('$_base/$id/toggle', {});
    if (res['success'] != true) throw Exception(res['message'] ?? 'Error.');
  }

  static Future<void> delete(int id) async {
    final res = await ApiService.delete('$_base/$id');
    if (res['success'] != true) throw Exception(res['message'] ?? 'Error.');
  }
}