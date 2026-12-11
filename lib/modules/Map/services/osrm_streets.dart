import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

const double _maxOriginDistanceMeters = 50000.0;
const Distance _geoDistance = Distance();

/// Recibe una lista de puntos ordenada: [Ubicación Actual, Parada 1, Parada 2, ..., Parada N]
Future<List<LatLng>> obtenerRutaCalles(List<LatLng> puntos) async {
  if (puntos.length < 2) return puntos;

  final puntosValidos = puntos
      .where((p) => p.latitude.isFinite && p.longitude.isFinite)
      .toList();
  if (puntosValidos.length < 2) return puntosValidos;

  final origenLejano =
      puntosValidos.length >= 3 &&
      _geoDistance.as(
            LengthUnit.Meter,
            puntosValidos.first,
            puntosValidos[1],
          ) >
          _maxOriginDistanceMeters;

  final candidatos = origenLejano ? puntosValidos.sublist(1) : puntosValidos;
  if (origenLejano) {
    debugPrint(
      'OSRM: origen a >50 km de la primera parada; calculando ruta solo entre paradas (${candidatos.length}).',
    );
  }

  final rutaCompleta = await _consultarOsrm(candidatos);
  if (rutaCompleta != null) return rutaCompleta;

  // Si falló incluyendo el origen, reintentar solo con las paradas si hay >= 3 puntos.
  if (!origenLejano && puntosValidos.length >= 3) {
    debugPrint(
      'OSRM: reintentando ruta sin origen (${puntosValidos.length - 1} paradas)...',
    );
    final rutaSinOrigen = await _consultarOsrm(puntosValidos.sublist(1));
    if (rutaSinOrigen != null) return rutaSinOrigen;
  }

  // Fallback por segmentos via OSRM para no perder calles si falla un tramo o hay >25 puntos.
  return _obtenerRutaPorSegmentos(candidatos);
}

Future<List<LatLng>?> _consultarOsrm(List<LatLng> puntos) async {
  if (puntos.length < 2) return null;

  final coordsString = puntos
      .map((p) => '${p.longitude},${p.latitude}')
      .join(';');

  final url = Uri.parse(
    'https://router.project-osrm.org/route/v1/driving/$coordsString?overview=full&geometries=geojson',
  );

  try {
    final response = await http
        .get(url, headers: {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      debugPrint('OSRM HTTP ${response.statusCode}: ${response.body}');
      return null;
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final code = data['code'] as String?;
    if (code != 'Ok') {
      debugPrint('OSRM code=$code: ${data['message'] ?? ''}');
      return null;
    }

    final routes = data['routes'] as List?;
    if (routes == null || routes.isEmpty) {
      debugPrint('OSRM sin rutas disponibles');
      return null;
    }

    final coords = routes[0]['geometry']['coordinates'] as List;
    return coords.map((c) {
      final punto = c as List;
      return LatLng(
        (punto[1] as num).toDouble(),
        (punto[0] as num).toDouble(),
      );
    }).toList();
  } catch (e) {
    debugPrint('OSRM error: $e');
    return null;
  }
}

Future<List<LatLng>> _obtenerRutaPorSegmentos(List<LatLng> puntos) async {
  final resultado = <LatLng>[];
  for (int i = 0; i < puntos.length - 1; i++) {
    final tramo =
        await _consultarOsrm([puntos[i], puntos[i + 1]]) ??
        _rutaFallback(puntos[i], puntos[i + 1]);
    if (i > 0 && tramo.isNotEmpty) {
      resultado.addAll(tramo.sublist(1));
    } else {
      resultado.addAll(tramo);
    }
  }
  return resultado;
}

List<LatLng> _rutaFallback(LatLng origen, LatLng destino) {
  const pasos = 20;
  return List.generate(pasos + 1, (i) {
    final t = i / pasos;
    return LatLng(
      origen.latitude + (destino.latitude - origen.latitude) * t,
      origen.longitude + (destino.longitude - origen.longitude) * t,
    );
  });
}