import 'package:latlong2/latlong.dart';

class BusEnMapa {
  final String id;
  final String placa;
  final String rutaNombre;
  final LatLng posicion;
  final bool enMovimiento;
  final int pasajeros;
  final String sede;
  final double heading;

  const BusEnMapa({
    required this.id,
    required this.placa,
    required this.rutaNombre,
    required this.posicion,
    required this.enMovimiento,
    required this.pasajeros,
    this.sede = 'UPTP',
    this.heading = 0,
  });

  /// Parsea un documento de `buses_activos` retornando `null` si faltan
  /// coordenadas válidas o si están en `(0.0, 0.0)`.
  static BusEnMapa? tryFromFirestore(String key, Map<String, dynamic> json) {
    final lat = _tryParseFiniteDouble(json['latitud'] ?? json['lat']);
    final lng = _tryParseFiniteDouble(json['longitud'] ?? json['lng']);
    if (lat == null || lng == null) return null;
    if (lat == 0.0 && lng == 0.0) return null;
    if (lat.abs() > 90 || lng.abs() > 180) return null;

    return _buildFromFirestore(key, json, LatLng(lat, lng));
  }

  factory BusEnMapa.fromFirestore(String key, Map<String, dynamic> json) {
    final lat = _parseDouble(json['latitud'] ?? json['lat']);
    final lng = _parseDouble(json['longitud'] ?? json['lng']);
    return _buildFromFirestore(key, json, LatLng(lat, lng));
  }

  static BusEnMapa _buildFromFirestore(
    String key,
    Map<String, dynamic> json,
    LatLng posicion,
  ) {
    final heading = _parseDouble(json['heading']);

    return BusEnMapa(
      id: key,
      placa: json['placa']?.toString() ?? json['unidad']?.toString() ?? 'S/N',
      rutaNombre:
          json['ruta_nombre']?.toString() ??
          json['ruta']?.toString() ??
          'Sin Ruta',
      posicion: posicion,
      enMovimiento: _parseBool(json['en_movimiento'] ?? json['enMovimiento']),
      pasajeros: _parseInt(json['pasajeros']),
      sede: json['sede']?.toString() ?? 'Acarigua',
      heading: heading,
    );
  }

  factory BusEnMapa.fromJson(Map<String, dynamic> json) {
    final vehiculo = _asMap(json['vehiculo'] ?? json['vehiculo_transporte']);
    final ruta = _asMap(
      json['bus_ruta'] ?? json['ruta_transporte'] ?? json['ruta'],
    );

    final rawLat = json['latitud'] ?? json['lat'] ?? json['lat_lgt'];
    final rawLng = json['longitud'] ?? json['lng'] ?? json['lng_lgt'];

    return BusEnMapa(
      id: (json['id'] ?? json['id_vjt'] ?? '').toString(),
      placa: (vehiculo['placa'] ?? vehiculo['placa_vtr'] ?? 'S/N').toString(),
      rutaNombre:
          (ruta['nombre'] ?? ruta['nombre_rtr'] ?? 'Ruta Genérica').toString(),
      posicion: LatLng(_parseDouble(rawLat), _parseDouble(rawLng)),
      enMovimiento:
          (json['estado'] ??
              json['estado_viaje'] ??
              json['estado_viaje_vjt']) ==
          'en_curso',
      pasajeros: _parseInt(
        json['pasajeros'] ??
            json['total_pasajeros'] ??
            json['total_pasajeros_vjt'],
      ),
      sede: (vehiculo['sede'] ?? 'UPTP').toString(),
      heading: _parseDouble(json['heading']),
    );
  }

  static double? _tryParseFiniteDouble(dynamic value) {
    double? parsed;
    if (value is num) {
      parsed = value.toDouble();
    } else if (value is String) {
      parsed = double.tryParse(value);
    }
    if (parsed == null || !parsed.isFinite) return null;
    return parsed;
  }

  static double _parseDouble(dynamic value, [double fallback = 0.0]) {
    return _tryParseFiniteDouble(value) ?? fallback;
  }

  static int _parseInt(dynamic value, [int fallback = 0]) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) {
      return int.tryParse(value) ??
          double.tryParse(value)?.toInt() ??
          fallback;
    }
    return fallback;
  }

  static bool _parseBool(dynamic value, [bool fallback = false]) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final lower = value.toLowerCase();
      if (lower == 'true' || lower == '1') return true;
      if (lower == 'false' || lower == '0') return false;
    }
    return fallback;
  }

  static Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return const <String, dynamic>{};
  }
}