import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../Bus/model/asistencia_pasajero_model.dart';
import '../../Bus/service/asistencia_pasajero_service.dart';
import '../../../services/notificaciones_service.dart';
import '../models/bus_model.dart';
import '../services/asistencia_service.dart';

typedef RegistrarProximidadFn =
    Future<ResultadoAsistencia> Function({required String viajeId});
typedef MostrarNotifFn =
    Future<void> Function({required String titulo, required String cuerpo});
typedef IncrementarFirestoreFn = Future<void> Function(String viajeId);

/// Coordina la detección de buses cercanos por GPS para registrar asistencia
/// de pasajeros con dwell timer (10 s), histéresis de salida, mutex de
/// concurrencia y validación anti-spoofing.
class ProximityAttendanceController {
  static const double maxAccuracyUserMarker = 50.0;
  static const double maxAccuracyAttendance = 60.0;
  static const Duration defaultDwellDuration = Duration(seconds: 10);

  final AsistenciaService _asistenciaService;
  final Map<String, BusEnMapa> Function() _getBusesActivos;
  final String? Function() _getViajeIdActivo;
  final bool Function() _isScreenCurrent;
  final ValueChanged<LatLng> _onUserLocationUpdated;
  final Future<BusCercano?> Function(List<BusCercano> candidatos)
  _onSelectMultipleBuses;
  final RegistrarProximidadFn _registrarFn;
  final MostrarNotifFn _mostrarNotifFn;
  final IncrementarFirestoreFn _incrementarFirestoreFn;
  final DateTime Function() _nowFn;
  final Duration _dwellDuration;

  StreamSubscription<Position>? _positionStream;
  Timer? _dwellTimer;
  Position? _ultimaPosicionValida;
  final Map<String, DateTime> _primerAvistamiento = {};
  bool _dialogoAbierto = false;
  bool _chequeando = false;
  bool _pausado = false;
  bool _iniciado = false;

  ProximityAttendanceController({
    AsistenciaService? asistenciaService,
    required Map<String, BusEnMapa> Function() getBusesActivos,
    required String? Function() getViajeIdActivo,
    required bool Function() isScreenCurrent,
    required ValueChanged<LatLng> onUserLocationUpdated,
    required Future<BusCercano?> Function(List<BusCercano> candidatos)
    onSelectMultipleBuses,
    RegistrarProximidadFn? registrarFn,
    MostrarNotifFn? mostrarNotifFn,
    IncrementarFirestoreFn? incrementarFirestoreFn,
    DateTime Function()? nowFn,
    Duration dwellDuration = defaultDwellDuration,
  }) : _asistenciaService = asistenciaService ?? AsistenciaService(),
       _getBusesActivos = getBusesActivos,
       _getViajeIdActivo = getViajeIdActivo,
       _isScreenCurrent = isScreenCurrent,
       _onUserLocationUpdated = onUserLocationUpdated,
       _onSelectMultipleBuses = onSelectMultipleBuses,
       _registrarFn =
           registrarFn ?? AsistenciaPasajeroService.registrarPorProximidad,
       _mostrarNotifFn = mostrarNotifFn ?? NotificacionesService.mostrarLocal,
       _incrementarFirestoreFn =
           incrementarFirestoreFn ?? _defaultIncrementarFirestore,
       _nowFn = nowFn ?? DateTime.now,
       _dwellDuration = dwellDuration;

  @visibleForTesting
  Map<String, DateTime> get primerAvistamiento =>
      Map.unmodifiable(_primerAvistamiento);

  void iniciar() {
    _pausado = false;
    _iniciado = true;

    final LocationSettings locationSettings =
        defaultTargetPlatform == TargetPlatform.android
            ? AndroidSettings(
                accuracy: LocationAccuracy.high,
                distanceFilter: 5,
                intervalDuration: const Duration(seconds: 5),
              )
            : const LocationSettings(
                accuracy: LocationAccuracy.high,
                distanceFilter: 5,
              );

    _positionStream?.cancel();
    _positionStream = Geolocator.getPositionStream(
      locationSettings: locationSettings,
    ).listen(
      (pos) => unawaited(actualizarPosicion(pos)),
      onError: (Object error) {
        debugPrint('Error stream asistencia GPS: $error');
      },
    );

    _iniciarDwellTimer();
  }

  void _iniciarDwellTimer() {
    _dwellTimer?.cancel();
    _dwellTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_pausado || _ultimaPosicionValida == null) return;
      if (_getBusesActivos().isEmpty) return;
      unawaited(reEvaluarConUltimaPosicion());
    });
  }

  void pausar() {
    _pausado = true;
    _positionStream?.pause();
    _dwellTimer?.cancel();
    _dwellTimer = null;
    _primerAvistamiento.clear();
  }

  void reanudar() {
    _pausado = false;
    _positionStream?.resume();
    if (_iniciado) {
      _iniciarDwellTimer();
    }
  }

  /// Registra una nueva posición GPS (inicial, última conocida o de stream) y
  /// evalúa proximidad si cumple la precisión mínima.
  Future<void> actualizarPosicion(Position pos) async {
    if (pos.isMocked) {
      debugPrint('Proximidad: posición simulada (mock GPS) ignorada.');
      return;
    }

    final miPos = LatLng(pos.latitude, pos.longitude);
    if (pos.accuracy <= maxAccuracyUserMarker) {
      _onUserLocationUpdated(miPos);
    }

    if (pos.accuracy > maxAccuracyAttendance) {
      debugPrint(
        'Proximidad: precisión insuficiente (${pos.accuracy.toStringAsFixed(1)}m > ${maxAccuracyAttendance}m).',
      );
      return;
    }

    _ultimaPosicionValida = pos;
    if (!_pausado) {
      await _chequearProximidadBus(pos);
    }
  }

  /// Re-evalúa cercanía y dwell timer usando la última posición válida (útil
  /// cuando el usuario está quieto o llegan snapshots de Firestore).
  Future<void> reEvaluarConUltimaPosicion() async {
    if (_pausado || _ultimaPosicionValida == null) return;
    if (_getBusesActivos().isEmpty) {
      _primerAvistamiento.clear();
      return;
    }
    await _chequearProximidadBus(_ultimaPosicionValida!);
  }

  Future<void> _chequearProximidadBus(Position pos) async {
    if (_pausado || pos.isMocked) return;
    if (pos.accuracy > maxAccuracyAttendance) return;
    if (_dialogoAbierto || _chequeando) return;

    _chequeando = true;
    try {
      final miPos = LatLng(pos.latitude, pos.longitude);
      final busesActivos = _getBusesActivos();
      final viajeActivo = _getViajeIdActivo();
      final ahora = _nowFn();

      // Histéresis: conservar dwell mientras siga dentro de radioSalidaMetros (55m)
      _primerAvistamiento.removeWhere((viajeId, _) {
        if (viajeId == viajeActivo) return true;
        final bus = busesActivos[viajeId];
        if (bus == null) return true;
        final dist = _asistenciaService.distanciaEntre(miPos, bus.posicion);
        if (dist > AsistenciaService.radioSalidaMetros) {
          debugPrint(
            'Proximidad: bus $viajeId salió de rango (${dist.toStringAsFixed(1)}m > ${AsistenciaService.radioSalidaMetros}m); reiniciando dwell.',
          );
          return true;
        }
        return false;
      });

      final cercanos = _asistenciaService
          .detectarBusesCercanos(miPos, busesActivos)
          .where((c) => c.viajeId != viajeActivo)
          .toList();

      if (cercanos.isEmpty) return;

      final listosParaRegistrar = <BusCercano>[];
      for (final c in cercanos) {
        final puede = await _asistenciaService.puedeRegistrar(c.viajeId);
        if (!puede) {
          _primerAvistamiento.remove(c.viajeId);
          debugPrint(
            'Proximidad: bus ${c.viajeId} (${c.bus.placa}) a ${c.distanciaMetros.toStringAsFixed(1)}m omitido por cooldown local.',
          );
          continue;
        }

        final inicio = _primerAvistamiento.putIfAbsent(c.viajeId, () => ahora);
        final dwell = ahora.difference(inicio);
        debugPrint(
          'Proximidad: bus ${c.viajeId} (${c.bus.placa}) a ${c.distanciaMetros.toStringAsFixed(1)}m (acc=${pos.accuracy.toStringAsFixed(1)}m), dwell=${dwell.inSeconds}s/${_dwellDuration.inSeconds}s.',
        );

        if (dwell >= _dwellDuration) {
          listosParaRegistrar.add(c);
        }
      }

      if (_pausado || listosParaRegistrar.isEmpty) return;

      if (listosParaRegistrar.length == 1) {
        final elegido = listosParaRegistrar.first;
        _primerAvistamiento.remove(elegido.viajeId);
        await _registrarAsistencia(elegido);
      } else {
        if (!_isScreenCurrent()) return;
        _dialogoAbierto = true;
        try {
          final seleccionado = await _onSelectMultipleBuses(
            listosParaRegistrar,
          );
          if (seleccionado != null) {
            _primerAvistamiento.remove(seleccionado.viajeId);
            await _registrarAsistencia(seleccionado);
          } else {
            for (final c in listosParaRegistrar) {
              _primerAvistamiento.remove(c.viajeId);
              await _asistenciaService.marcarRegistrado(c.viajeId);
            }
          }
        } finally {
          _dialogoAbierto = false;
        }
      }
    } finally {
      _chequeando = false;
    }
  }

  Future<void> _registrarAsistencia(BusCercano candidato) async {
    try {
      final resultado = await _registrarFn(viajeId: candidato.viajeId);
      debugPrint(
        'Proximidad: API viaje=${candidato.viajeId} -> exito=${resultado.exito}, yaRegistrado=${resultado.yaRegistrado}, offline=${resultado.offline}, msg=${resultado.mensaje}',
      );

      if (resultado.exito || resultado.yaRegistrado) {
        await _asistenciaService.marcarRegistrado(candidato.viajeId);
      }

      if (resultado.exito && !resultado.yaRegistrado && !resultado.offline) {
        await _mostrarNotifFn(
          titulo: 'Asistencia registrada',
          cuerpo: 'Subiste al bus ${candidato.bus.placa}',
        );
        await _incrementarFirestoreFn(candidato.viajeId);
        debugPrint(
          'Proximidad: notificación enviada e incremento Firestore solicitado para viaje=${candidato.viajeId}.',
        );
      }
    } catch (e) {
      debugPrint('Proximidad: error registrando asistencia: $e');
    }
  }

  static Future<void> _defaultIncrementarFirestore(String viajeId) async {
    try {
      await FirebaseFirestore.instance
          .collection('buses_activos')
          .doc(viajeId)
          .update({'pasajeros': FieldValue.increment(1)});
    } catch (e) {
      debugPrint('Proximidad: error incrementando pasajeros en Firestore: $e');
    }
  }

  void dispose() {
    _dwellTimer?.cancel();
    _dwellTimer = null;
    _positionStream?.cancel();
    _positionStream = null;
    _primerAvistamiento.clear();
  }
}
