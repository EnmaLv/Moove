import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../../services/sync_service.dart';

class TrackingService {
  static const double _maxAccuracyMeters = 50.0;

  StreamSubscription<Position>? _positionStream;
  StreamSubscription<DocumentSnapshot>? _docSubscription;
  Timer? _heartbeatTimer;

  DateTime? _ultimaActualizacion;
  DateTime? get ultimaActualizacion => _ultimaActualizacion;

  LatLng? _ultimaPosicion;
  double _ultimoHeading = 0.0;
  String? _placaActiva;
  String? _rutaNombreActiva;
  String? _sedeActiva;

  final CollectionReference _busesRef = FirebaseFirestore.instance.collection(
    'buses_activos',
  );

  Future<bool> solicitarPermisos() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return false;

    LocationPermission permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) return false;
    }

    if (permission == LocationPermission.deniedForever) {
      return false;
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final notifStatus = await Permission.notification.status;
        if (notifStatus.isDenied) {
          await Permission.notification.request();
        }
      } catch (e) {
        debugPrint('No se pudo solicitar permiso de notificaciones: $e');
      }
    }

    return true;
  }

  void iniciarTracking({
    required String viajeId,
    required String placa,
    required String rutaNombre,
    required String sede,
    LatLng? posicionInicial,
    required Function(Position pos) onPositionChanged,
    VoidCallback? onCanceladoExternamente,
  }) {
    _ultimaPosicion = posicionInicial;
    _ultimoHeading = 0.0;
    _placaActiva = placa;
    _rutaNombreActiva = rutaNombre;
    _sedeActiva = sede;

    final LocationSettings locationSettings =
        defaultTargetPlatform == TargetPlatform.android
            ? AndroidSettings(
                accuracy: LocationAccuracy.high,
                distanceFilter: 15,
                intervalDuration: const Duration(seconds: 5),
                foregroundNotificationConfig:
                    const ForegroundNotificationConfig(
                  notificationTitle: 'Moove · Ruta en curso',
                  notificationText:
                      'Compartiendo ubicación del bus en tiempo real',
                  notificationChannelName: 'Rastreo de ruta',
                  enableWakeLock: true,
                  enableWifiLock: true,
                  setOngoing: true,
                ),
              )
            : const LocationSettings(
                accuracy: LocationAccuracy.high,
                distanceFilter: 15,
              );

    _busesRef.doc(viajeId).set({
      'viaje_id': viajeId,
      'placa': placa,
      'ruta_nombre': rutaNombre,
      'sede': sede,
      'pasajeros': 0,
      'en_movimiento': false,
      if (posicionInicial != null) ...{
        'latitud': posicionInicial.latitude,
        'longitud': posicionInicial.longitude,
        'heading': 0.0,
      },
      'ultima_actualizacion': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true)).catchError((error) {
      debugPrint('Error inicializando bus en Firestore: $error');
    });

    _docSubscription?.cancel();
    _docSubscription = _busesRef.doc(viajeId).snapshots().listen(
      (snapshot) async {
        if (!snapshot.exists && _positionStream != null) {
          debugPrint(
            "Documento $viajeId eliminado externamente. Deteniendo GPS...",
          );
          await detenerSoloLocal();
          onCanceladoExternamente?.call();
        }
      },
      onError: (Object error) {
        debugPrint('Error en listener Firestore de tracking ($viajeId): $error');
      },
    );

    _positionStream?.cancel();
    _heartbeatTimer?.cancel();

    _ultimaActualizacion = DateTime.now();

    _positionStream = Geolocator.getPositionStream(
      locationSettings: locationSettings,
    ).listen(
      (Position position) async {
        if (position.isMocked) {
          debugPrint('Posición simulada (mock GPS) ignorada en tracking.');
          return;
        }
        if (position.accuracy > _maxAccuracyMeters) {
          debugPrint(
            'Posición ignorada por baja precisión (${position.accuracy}m).',
          );
          return;
        }

        _ultimaActualizacion = DateTime.now();

        await _procesarYEnviarPunto(
          viajeId: viajeId,
          position: position,
          velocidadKmh: position.speed * 3.6,
          onPositionChanged: onPositionChanged,
        );
      },
      onError: (Object error) {
        debugPrint('Error en stream GPS de tracking: $error');
      },
    );

    _heartbeatTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_ultimaActualizacion == null) return;

      final segundosSinMovimiento =
          DateTime.now().difference(_ultimaActualizacion!).inSeconds;

      if (segundosSinMovimiento >= 15) {
        _ultimaActualizacion = DateTime.now();

        // Solo refresca presencia en Firestore sin saturar SQLite/HTTP con puntos repetidos.
        _busesRef.doc(viajeId).set({
          'viaje_id': viajeId,
          if (_placaActiva != null) 'placa': _placaActiva,
          if (_rutaNombreActiva != null) 'ruta_nombre': _rutaNombreActiva,
          if (_sedeActiva != null) 'sede': _sedeActiva,
          'en_movimiento': false,
          if (_ultimaPosicion != null) ...{
            'latitud': _ultimaPosicion!.latitude,
            'longitud': _ultimaPosicion!.longitude,
            'heading': _ultimoHeading,
          },
          'ultima_actualizacion': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true)).catchError((error) {
          debugPrint('Error Firestore heartbeat: $error');
        });
      }
    });
  }

  Future<void> _procesarYEnviarPunto({
    required String viajeId,
    required Position position,
    required double velocidadKmh,
    required Function(Position pos) onPositionChanged,
  }) async {
    _ultimaPosicion = LatLng(position.latitude, position.longitude);
    _ultimoHeading = position.heading.isFinite ? position.heading : 0.0;

    await SyncService.instance.enqueue(
      type: 'gps',
      endpoint: '/viajes/$viajeId/gps',
      payload: {
        'lat': position.latitude,
        'lng': position.longitude,
        'velocidad': velocidadKmh,
        'heading': _ultimoHeading,
        'timestamp': DateTime.now().toUtc().toIso8601String(),
      },
    );

    SyncService.instance.flush();

    onPositionChanged(position);

    _busesRef.doc(viajeId).set({
      'viaje_id': viajeId,
      if (_placaActiva != null) 'placa': _placaActiva,
      if (_rutaNombreActiva != null) 'ruta_nombre': _rutaNombreActiva,
      if (_sedeActiva != null) 'sede': _sedeActiva,
      'latitud': position.latitude,
      'longitud': position.longitude,
      'en_movimiento': velocidadKmh > 0.5,
      'heading': _ultimoHeading,
      'ultima_actualizacion': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true)).catchError((error) {
      debugPrint("Error Firestore: $error");
    });
  }

  /// Detiene streams y timers localmente sin borrar el documento en Firestore
  /// (usado cuando la sesión expira o el viaje ya fue eliminado externamente).
  Future<void> detenerSoloLocal() async {
    await _docSubscription?.cancel();
    _docSubscription = null;

    await _positionStream?.cancel();
    _positionStream = null;

    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;

    _ultimaActualizacion = null;
    _ultimaPosicion = null;
    _ultimoHeading = 0.0;
    _placaActiva = null;
    _rutaNombreActiva = null;
    _sedeActiva = null;
  }

  Future<void> detenerTracking(String? viajeId) async {
    await detenerSoloLocal();

    if (viajeId != null && viajeId.isNotEmpty) {
      try {
        final docRef = _busesRef.doc(viajeId);
        final snap = await docRef.get();
        if (snap.exists) {
          await docRef.delete();
          debugPrint("Bus $viajeId removido con éxito de Firestore.");
        }
      } catch (e) {
        debugPrint("Error al remover bus de Firestore: $e");
      }
    }
  }
}