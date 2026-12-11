import 'package:latlong2/latlong.dart';

/// Representa una parada con coordenadas ya validadas para el mapa.
class ParadaMapa {
  final LatLng punto;
  final String nombre;

  const ParadaMapa({required this.punto, required this.nombre});

  static ParadaMapa? tryParse(
    dynamic raw, {
    String fallbackNombre = 'Parada',
  }) {
    if (raw is! Map) return null;
    final lat = double.tryParse(
      raw['lat']?.toString() ?? raw['latitud']?.toString() ?? '',
    );
    final lng = double.tryParse(
      raw['lng']?.toString() ?? raw['longitud']?.toString() ?? '',
    );
    if (lat == null || lng == null || !lat.isFinite || !lng.isFinite) {
      return null;
    }
    return ParadaMapa(
      punto: LatLng(lat, lng),
      nombre: raw['nombre']?.toString() ?? fallbackNombre,
    );
  }
}
