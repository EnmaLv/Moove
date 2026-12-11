import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../Bus/service/asistencia_pasajero_service.dart';
import '../../../services/notificaciones_service.dart';
import '../models/bus_model.dart';
import '../services/asistencia_service.dart';

/// Coordina la detección de buses cercanos por GPS para registrar asistencia
/// de pasajeros con mutex de concurrencia y validación anti-spoofing.
class ProximityAttendanceController {
  static const double maxAccuracyUserMarker = 50.0;
  static const double maxAccuracyAttendance = 30.0;

  final AsistenciaService _asistenciaService;
  final Map<String, BusEnMapa> Function() _getBusesActivos;
  final String? Function() _getViajeIdActivo;
  final bool Function() _isScreenCurrent;
  final ValueChanged<LatLng> _onUserLocationUpdated;
  final Future<BusCercano?> Function(List<BusCercano> candidatos)
  _onSelectMultipleBuses;

  StreamSubscription<Position>? _positionStream;
  bool _dialogoAbierto = false;
  bool _chequeando = false;
  bool _pausado = false;

  ProximityAttendanceController({
    AsistenciaService? asistenciaService,
    required Map<String, BusEnMapa> Function() getBusesActivos,
    required String? Function() getViajeIdActivo,
    required bool Function() isScreenCurrent,
    required ValueChanged<LatLng> onUserLocationUpdated,
    required Future<BusCercano?> Function(List<BusCercano> candidatos)
    onSelectMultipleBuses,
  }) : _asistenciaService = asistenciaService ?? AsistenciaService(),
       _getBusesActivos = getBusesActivos,
       _getViajeIdActivo = getViajeIdActivo,
       _isScreenCurrent = isScreenCurrent,
       _onUserLocationUpdated = onUserLocationUpdated,
       _onSelectMultipleBuses = onSelectMultipleBuses;

  void iniciar() {
    const locationSettings = LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 5,
    );

    _positionStream?.cancel();
    _positionStream = Geolocator.getPositionStream(
      locationSettings: locationSettings,
    ).listen(
      _chequearProximidadBus,
      onError: (Object error) {
        debugPrint('Error stream asistencia GPS: $error');
      },
    );
  }

  void pausar() {
    _pausado = true;
    _positionStream?.pause();
  }

  void reanudar() {
    _pausado = false;
    _positionStream?.resume();
  }

  Future<void> _chequearProximidadBus(Position pos) async {
    if (_pausado || pos.isMocked) return;

    final miPos = LatLng(pos.latitude, pos.longitude);
    if (pos.accuracy <= maxAccuracyUserMarker) {
      _onUserLocationUpdated(miPos);
    }

    if (pos.accuracy > maxAccuracyAttendance) return;
    if (_dialogoAbierto || _chequeando) return;

    _chequeando = true;
    try {
      final viajeActivo = _getViajeIdActivo();
      final cercanos = _asistenciaService
          .detectarBusesCercanos(miPos, _getBusesActivos())
          .where((c) => c.viajeId != viajeActivo)
          .toList();

      final candidatos = <BusCercano>[];
      for (final c in cercanos) {
        if (await _asistenciaService.puedeRegistrar(c.viajeId)) {
          candidatos.add(c);
        }
      }

      if (_pausado || candidatos.isEmpty) return;

      if (candidatos.length == 1) {
        await _registrarAsistencia(candidatos.first);
      } else {
        if (!_isScreenCurrent()) return;
        _dialogoAbierto = true;
        try {
          final seleccionado = await _onSelectMultipleBuses(candidatos);
          if (seleccionado != null) {
            await _registrarAsistencia(seleccionado);
          } else {
            for (final c in candidatos) {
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
      final resultado = await AsistenciaPasajeroService.registrarPorProximidad(
        viajeId: candidato.viajeId,
      );

      if (resultado.exito || resultado.yaRegistrado) {
        await _asistenciaService.marcarRegistrado(candidato.viajeId);
      }

      if (resultado.exito && !resultado.yaRegistrado && !resultado.offline) {
        await NotificacionesService.mostrarLocal(
          titulo: 'Asistencia registrada',
          cuerpo: 'Subiste al bus ${candidato.bus.placa}',
        );
        await _incrementarPasajerosFirestore(candidato.viajeId);
      }
    } catch (e) {
      debugPrint('Error registrando asistencia: $e');
    }
  }

  Future<void> _incrementarPasajerosFirestore(String viajeId) async {
    try {
      await FirebaseFirestore.instance
          .collection('buses_activos')
          .doc(viajeId)
          .update({'pasajeros': FieldValue.increment(1)});
    } catch (e) {
      debugPrint('Error incrementando pasajeros en Firestore: $e');
    }
  }

  void dispose() {
    _positionStream?.cancel();
    _positionStream = null;
  }
}
