import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../models/parada_mapa.dart';
import '../services/osrm_streets.dart';

typedef ObtenerRutaFn = Future<List<LatLng>> Function(List<LatLng> puntos);
typedef DistanceFn = double Function(LatLng a, LatLng b);

/// Controla el estado de la ruta activa, progreso por paradas, snap sobre la
/// polilínea y recálculo dinámico cuando el conductor se desvía.
class RouteSessionController extends ChangeNotifier {
  static const double radioCheckpoint = 45.0;
  static const double umbralSaltoMetros = 60.0;
  static const double maxSnapMetros = 80.0;
  static const double umbralClusterMetros = 50.0;
  static const double umbralDesvioMetros = 75.0;
  static const double maxAccuracyDesvioMetros = 50.0;
  static const double maxDistanciaParadaRecalculoMetros = 50000.0;
  static const Duration cooldownRecalculo = Duration(seconds: 15);
  static const int maxHistorialPuntos = 2000;

  final ObtenerRutaFn _obtenerRutaFn;
  final DateTime Function() _nowFn;
  final DistanceFn _distanceFn;

  String? _viajeIdActivo;
  num _kmInicio = 0;
  List<ParadaMapa> _paradasRuta = const [];
  List<LatLng> _rutaCalles = const [];
  List<LatLng> _historialRecorrido = [];
  int _indicePuntoActual = 0;
  int _indiceParadaObjetivo = 0;
  bool _trackingActivo = false;
  bool _recalculandoRuta = false;
  DateTime? _ultimoRecalculo;

  RouteSessionController({
    ObtenerRutaFn? obtenerRutaFn,
    DateTime Function()? nowFn,
    DistanceFn? distanceFn,
  }) : _obtenerRutaFn = obtenerRutaFn ?? obtenerRutaCalles,
       _nowFn = nowFn ?? DateTime.now,
       _distanceFn = distanceFn ?? _defaultDistance;

  static double _defaultDistance(LatLng a, LatLng b) {
    return Geolocator.distanceBetween(
      a.latitude,
      a.longitude,
      b.latitude,
      b.longitude,
    );
  }

  String? get viajeIdActivo => _viajeIdActivo;
  num get kmInicio => _kmInicio;
  List<ParadaMapa> get paradasRuta => _paradasRuta;
  List<LatLng> get rutaCalles => _rutaCalles;
  List<LatLng> get historialRecorrido => List.unmodifiable(_historialRecorrido);
  int get indicePuntoActual => _indicePuntoActual;
  int get indiceParadaObjetivo => _indiceParadaObjetivo;
  bool get trackingActivo => _trackingActivo;
  bool get recalculandoRuta => _recalculandoRuta;
  DateTime? get ultimoRecalculo => _ultimoRecalculo;
  bool get rutaCompletada =>
      _trackingActivo && _indiceParadaObjetivo >= _paradasRuta.length;

  /// Inicializa una sesión de ruta activa con paradas y geometría calculada.
  void iniciarSesion({
    required String viajeId,
    required num kmInicio,
    required List<ParadaMapa> paradas,
    required List<LatLng> rutaCalles,
    int paradaInicial = 0,
  }) {
    _viajeIdActivo = viajeId;
    _kmInicio = kmInicio;
    _paradasRuta = List.unmodifiable(paradas);
    _rutaCalles = List.unmodifiable(rutaCalles);
    _historialRecorrido = [];
    _indicePuntoActual = 0;
    _indiceParadaObjetivo = paradaInicial.clamp(0, paradas.length);
    _trackingActivo = true;
    _recalculandoRuta = false;
    _ultimoRecalculo = null;
    notifyListeners();
  }

  /// Limpia todo el estado de la sesión de ruta activa.
  void reset() {
    _viajeIdActivo = null;
    _kmInicio = 0;
    _paradasRuta = const [];
    _rutaCalles = const [];
    _historialRecorrido = [];
    _indicePuntoActual = 0;
    _indiceParadaObjetivo = 0;
    _trackingActivo = false;
    _recalculandoRuta = false;
    _ultimoRecalculo = null;
    notifyListeners();
  }

  /// Estima el índice de la primera parada objetivo al restaurar un viaje en curso.
  int estimarParadaObjetivoInicial(LatLng origen, List<ParadaMapa> paradas) {
    if (paradas.isEmpty) return 0;
    int mejorIndice = 0;
    double menorDist = double.infinity;

    for (int i = 0; i < paradas.length; i++) {
      final d = _distanceFn(origen, paradas[i].punto);
      if (d < menorDist) {
        menorDist = d;
        mejorIndice = i;
      }
    }

    if (menorDist > 500) {
      return 0;
    }

    if (menorDist <= radioCheckpoint && mejorIndice < paradas.length - 1) {
      return mejorIndice + 1;
    }
    return mejorIndice;
  }

  /// Construye la lista de waypoints omitiendo el origen si supera 50 km de la primera parada.
  List<LatLng> construirSecuenciaRuta(
    LatLng origen,
    List<ParadaMapa> paradas,
    int paradaInicial,
  ) {
    final inicio = paradaInicial.clamp(0, paradas.length);
    final paradasPendientes = paradas
        .sublist(inicio)
        .map((p) => p.punto)
        .toList();
    final origenLejano =
        paradasPendientes.length >= 2 &&
        _distanceFn(origen, paradasPendientes.first) >
            maxDistanciaParadaRecalculoMetros;
    return origenLejano ? paradasPendientes : [origen, ...paradasPendientes];
  }

  /// Retorna el índice más cercano en `_rutaCalles` respetando ventana local,
  /// anti-salto en rutas circulares y umbral máximo de 80 m fuera de ruta.
  int puntoMasCercano(LatLng pos) {
    return _buscarPuntoMasCercanoConDistancia(pos).indice;
  }

  ({int indice, double distanciaMinima}) _buscarPuntoMasCercanoConDistancia(
    LatLng pos,
  ) {
    if (_rutaCalles.isEmpty) {
      return (indice: 0, distanciaMinima: double.infinity);
    }

    const ventanaBusqueda = 40;
    final limite = (_indicePuntoActual + ventanaBusqueda).clamp(
      0,
      _rutaCalles.length - 1,
    );

    int mejor = _indicePuntoActual;
    double menorDist = double.infinity;
    for (int i = _indicePuntoActual; i <= limite; i++) {
      final d = _distanceFn(pos, _rutaCalles[i]);
      if (d < menorDist) {
        menorDist = d;
        mejor = i;
      }
    }

    if (menorDist <= umbralSaltoMetros) {
      return (indice: mejor, distanciaMinima: menorDist);
    }

    double menorTotal = menorDist;
    if (limite < _rutaCalles.length - 1) {
      int mejorSalto = _indicePuntoActual;
      double distSalto = double.infinity;
      bool entroEnCluster = false;

      for (int i = limite + 1; i < _rutaCalles.length; i++) {
        final d = _distanceFn(pos, _rutaCalles[i]);
        if (d < distSalto) {
          distSalto = d;
          mejorSalto = i;
        }
        if (d <= umbralClusterMetros) {
          entroEnCluster = true;
        } else if (entroEnCluster && d > maxSnapMetros) {
          // Ya pasamos el primer tramo coincidente; evitar saltar al retorno en rutas circulares.
          break;
        }
      }

      menorTotal = math.min(menorDist, distSalto);
      if (distSalto <= maxSnapMetros) {
        return (indice: mejorSalto, distanciaMinima: distSalto);
      }
    }

    if (menorDist <= maxSnapMetros) {
      return (indice: mejor, distanciaMinima: menorDist);
    }
    return (indice: _indicePuntoActual, distanciaMinima: menorTotal);
  }

  /// Avanza `_indiceParadaObjetivo` si `posicionActual` entra en el radio del checkpoint.
  bool actualizarProgresoPorParadas(LatLng posicionActual) {
    if (_indiceParadaObjetivo >= _paradasRuta.length) return false;

    final parada = _paradasRuta[_indiceParadaObjetivo];
    final distancia = _distanceFn(posicionActual, parada.punto);

    if (distancia <= radioCheckpoint) {
      _indiceParadaObjetivo++;
      notifyListeners();
      return true;
    }
    return false;
  }

  /// Procesa una nueva coordenada del conductor y devuelve si cambió el progreso
  /// sobre la polilínea y si corresponde disparar recálculo por desvío.
  ({bool cambioIndice, double distanciaMinima, bool debeRecalcular})
  actualizarPosicion(LatLng pos, {double accuracy = 0.0}) {
    final match = _buscarPuntoMasCercanoConDistancia(pos);
    final cambioIndice = match.indice != _indicePuntoActual;
    _indicePuntoActual = match.indice;

    actualizarProgresoPorParadas(pos);

    final recalcular = debeRecalcularRuta(
      pos,
      distanciaMinima: match.distanciaMinima,
      accuracy: accuracy,
    );

    if (cambioIndice) {
      notifyListeners();
    }

    return (
      cambioIndice: cambioIndice,
      distanciaMinima: match.distanciaMinima,
      debeRecalcular: recalcular,
    );
  }

  /// Determina si se cumplen las condiciones de desvío y cooldown para recalcular.
  bool debeRecalcularRuta(
    LatLng pos, {
    required double distanciaMinima,
    double accuracy = 0.0,
  }) {
    if (!_trackingActivo || _recalculandoRuta || _rutaCalles.isEmpty) {
      return false;
    }
    if (_indiceParadaObjetivo >= _paradasRuta.length) {
      return false;
    }
    if (accuracy > maxAccuracyDesvioMetros) {
      return false;
    }
    if (distanciaMinima <= umbralDesvioMetros) {
      return false;
    }
    final distSiguienteParada = _distanceFn(
      pos,
      _paradasRuta[_indiceParadaObjetivo].punto,
    );
    if (distSiguienteParada > maxDistanciaParadaRecalculoMetros) {
      return false;
    }
    if (_ultimoRecalculo != null &&
        _nowFn().difference(_ultimoRecalculo!) < cooldownRecalculo) {
      return false;
    }
    return true;
  }

  /// Recalcula la ruta desde `pos` hacia las paradas pendientes si hay desvío válido.
  Future<bool> recalcularSiDesviado(
    LatLng pos, {
    required double distanciaMinima,
    double accuracy = 0.0,
  }) async {
    if (!debeRecalcularRuta(
      pos,
      distanciaMinima: distanciaMinima,
      accuracy: accuracy,
    )) {
      return false;
    }

    final viajeIdEnCurso = _viajeIdActivo;
    final paradaObjetivoAlIniciar = _indiceParadaObjetivo;

    _recalculandoRuta = true;
    _ultimoRecalculo = _nowFn();
    notifyListeners();

    try {
      final waypoints = <LatLng>[
        pos,
        ..._paradasRuta.sublist(paradaObjetivoAlIniciar).map((p) => p.punto),
      ];

      final nuevosPuntos = await _obtenerRutaFn(waypoints);
      if (!_trackingActivo || _viajeIdActivo != viajeIdEnCurso) {
        return false;
      }
      if (nuevosPuntos.length < 2) {
        return false;
      }

      if (_indicePuntoActual > 0 && _rutaCalles.isNotEmpty) {
        final segmentoRecorrido = _rutaCalles.sublist(
          0,
          _indicePuntoActual.clamp(0, _rutaCalles.length),
        );
        _historialRecorrido.addAll(segmentoRecorrido);
        if (_historialRecorrido.length > maxHistorialPuntos) {
          _historialRecorrido = _historialRecorrido.sublist(
            _historialRecorrido.length - maxHistorialPuntos,
          );
        }
      }

      _rutaCalles = List.unmodifiable(nuevosPuntos);
      _indicePuntoActual = 0;
      _ultimoRecalculo = _nowFn();
      debugPrint(
        'Ruta recalculada dinámicamente desde ${pos.latitude},${pos.longitude} (${nuevosPuntos.length} pts).',
      );
      return true;
    } catch (e) {
      debugPrint('Error en recálculo dinámico de ruta: $e');
      return false;
    } finally {
      _recalculandoRuta = false;
      notifyListeners();
    }
  }

  /// Construye las polilíneas de ruta pendiente (rojo translúcido) y recorrida (rojo sólido).
  List<Polyline> construirPolylines(Color color) {
    if (!_trackingActivo) return const [];
    final polylines = <Polyline>[];

    if (_rutaCalles.isNotEmpty) {
      polylines.add(
        Polyline(
          points: _rutaCalles,
          strokeWidth: 5.0,
          color: color.withValues(alpha: 0.35),
        ),
      );
    }

    if (_historialRecorrido.isNotEmpty) {
      polylines.add(
        Polyline(
          points: _historialRecorrido,
          strokeWidth: 5.0,
          color: color,
        ),
      );
    }

    if (_indicePuntoActual > 0 && _rutaCalles.isNotEmpty) {
      polylines.add(
        Polyline(
          points: _rutaCalles.sublist(
            0,
            _indicePuntoActual.clamp(1, _rutaCalles.length),
          ),
          strokeWidth: 5.0,
          color: color,
        ),
      );
    }

    return polylines;
  }

  /// Calcula la distancia total en kilómetros considerando historial y ruta activa.
  double calcularDistanciaTotalKm() {
    double totalMetros = 0;
    for (int i = 0; i < _historialRecorrido.length - 1; i++) {
      totalMetros += _distanceFn(
        _historialRecorrido[i],
        _historialRecorrido[i + 1],
      );
    }
    for (int i = 0; i < _rutaCalles.length - 1; i++) {
      totalMetros += _distanceFn(_rutaCalles[i], _rutaCalles[i + 1]);
    }
    return totalMetros / 1000;
  }
}
