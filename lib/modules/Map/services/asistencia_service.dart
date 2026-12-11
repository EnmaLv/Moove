import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/bus_model.dart';

class BusCercano {
  final String viajeId;
  final BusEnMapa bus;
  final double distanciaMetros;

  const BusCercano({
    required this.viajeId,
    required this.bus,
    required this.distanciaMetros,
  });
}

class AsistenciaService {
  static const double radioMetros = 40.0;
  static const double radioSalidaMetros = 55.0;
  static const Duration cooldown = Duration(minutes: 10);
  static const _prefsPrefix = 'asistencia_ultimo_';

  final double Function(LatLng a, LatLng b) _distanceFn;

  AsistenciaService({double Function(LatLng a, LatLng b)? distanceFn})
    : _distanceFn = distanceFn ?? _defaultDistance;

  static double _defaultDistance(LatLng a, LatLng b) {
    return Geolocator.distanceBetween(
      a.latitude,
      a.longitude,
      b.latitude,
      b.longitude,
    );
  }

  double distanciaEntre(LatLng a, LatLng b) => _distanceFn(a, b);

  List<BusCercano> detectarBusesCercanos(
    LatLng miPosicion,
    Map<String, BusEnMapa> busesActivos, {
    double maxRadio = radioMetros,
  }) {
    final resultado = <BusCercano>[];

    busesActivos.forEach((viajeId, bus) {
      final distancia = _distanceFn(miPosicion, bus.posicion);

      if (distancia <= maxRadio) {
        resultado.add(
          BusCercano(viajeId: viajeId, bus: bus, distanciaMetros: distancia),
        );
      }
    });

    resultado.sort((a, b) => a.distanciaMetros.compareTo(b.distanciaMetros));
    return resultado;
  }

  Future<bool> puedeRegistrar(String viajeId) async {
    final prefs = await SharedPreferences.getInstance();
    await _limpiarExpirados(prefs);
    final ultimaMs = prefs.getInt('$_prefsPrefix$viajeId');
    if (ultimaMs == null) return true;
    final ultima = DateTime.fromMillisecondsSinceEpoch(ultimaMs);
    return DateTime.now().difference(ultima) > cooldown;
  }

  Future<void> marcarRegistrado(String viajeId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      '$_prefsPrefix$viajeId',
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<void> _limpiarExpirados(SharedPreferences prefs) async {
    final ahora = DateTime.now();
    final keys = prefs.getKeys().where((k) => k.startsWith(_prefsPrefix));
    for (final key in keys) {
      final ms = prefs.getInt(key);
      if (ms == null ||
          ahora.difference(DateTime.fromMillisecondsSinceEpoch(ms)) >
              cooldown) {
        await prefs.remove(key);
      }
    }
  }
}