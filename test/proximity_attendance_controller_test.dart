import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:moove/modules/Bus/model/asistencia_pasajero_model.dart';
import 'package:moove/modules/Map/controllers/proximity_attendance_controller.dart';
import 'package:moove/modules/Map/models/bus_model.dart';
import 'package:moove/modules/Map/services/asistencia_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const geo = Distance();

  double pureDistance(LatLng a, LatLng b) {
    return geo.as(LengthUnit.Meter, a, b);
  }

  Position makePos({
    required double lat,
    required double lng,
    double accuracy = 10.0,
    bool isMocked = false,
  }) {
    return Position(
      longitude: lng,
      latitude: lat,
      timestamp: DateTime(2026, 12, 11, 9, 0, 0),
      accuracy: accuracy,
      altitude: 0.0,
      altitudeAccuracy: 0.0,
      heading: 0.0,
      headingAccuracy: 0.0,
      speed: 0.0,
      speedAccuracy: 0.0,
      isMocked: isMocked,
    );
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ProximityAttendanceController', () {
    const busPos = LatLng(9.5819, -69.2171);
    final busActivo = BusEnMapa(
      id: '3',
      placa: 'AB123CD',
      rutaNombre: 'Ruta Centro',
      posicion: busPos,
      enMovimiento: true,
      pasajeros: 5,
    );

    test(
      'dwell timer: no registra en t=0s ni t=5s, sí registra en t=10s estando quieto',
      () async {
        DateTime reloj = DateTime(2026, 12, 11, 9, 0, 0);
        final registros = <String>[];
        final notifs = <String>[];
        final increments = <String>[];

        final ctrl = ProximityAttendanceController(
          asistenciaService: AsistenciaService(distanceFn: pureDistance),
          getBusesActivos: () => {'3': busActivo},
          getViajeIdActivo: () => null,
          isScreenCurrent: () => true,
          onUserLocationUpdated: (_) {},
          onSelectMultipleBuses: (_) async => null,
          nowFn: () => reloj,
          registrarFn: ({required String viajeId}) async {
            registros.add(viajeId);
            return const ResultadoAsistencia(
              exito: true,
              mensaje: 'Asistencia registrada',
            );
          },
          mostrarNotifFn: ({
            required String titulo,
            required String cuerpo,
          }) async {
            notifs.add('$titulo: $cuerpo');
          },
          incrementarFirestoreFn: (viajeId) async {
            increments.add(viajeId);
          },
        );
        addTearDown(ctrl.dispose);

        // Pasajero a ~20 m del bus (dentro de radioMetros = 40 m)
        final posCerca = makePos(lat: 9.58172, lng: -69.2171, accuracy: 25.0);

        // t = 0 s -> inicia dwell, no registra
        await ctrl.actualizarPosicion(posCerca);
        expect(registros, isEmpty);
        expect(ctrl.primerAvistamiento.containsKey('3'), isTrue);

        // t = 5 s -> reevaluación estacionaria, aún < 10 s
        reloj = reloj.add(const Duration(seconds: 5));
        await ctrl.reEvaluarConUltimaPosicion();
        expect(registros, isEmpty);

        // t = 10 s -> cumple dwell, registra, notifica e incrementa Firestore
        reloj = reloj.add(const Duration(seconds: 5));
        await ctrl.reEvaluarConUltimaPosicion();
        expect(registros, ['3']);
        expect(notifs.length, 1);
        expect(increments, ['3']);
      },
    );

    test('salir del rango (>55m) reinicia el dwell timer', () async {
      DateTime reloj = DateTime(2026, 12, 11, 9, 0, 0);
      final registros = <String>[];

      final ctrl = ProximityAttendanceController(
        asistenciaService: AsistenciaService(distanceFn: pureDistance),
        getBusesActivos: () => {'3': busActivo},
        getViajeIdActivo: () => null,
        isScreenCurrent: () => true,
        onUserLocationUpdated: (_) {},
        onSelectMultipleBuses: (_) async => null,
        nowFn: () => reloj,
        registrarFn: ({required String viajeId}) async {
          registros.add(viajeId);
          return const ResultadoAsistencia(exito: true, mensaje: 'OK');
        },
        mostrarNotifFn: ({
          required String titulo,
          required String cuerpo,
        }) async {},
        incrementarFirestoreFn: (_) async {},
      );
      addTearDown(ctrl.dispose);

      final posCerca = makePos(lat: 9.5818, lng: -69.2171);
      final posLejos = makePos(lat: 9.5810, lng: -69.2171); // ~100 m (> 55 m)

      await ctrl.actualizarPosicion(posCerca);
      expect(ctrl.primerAvistamiento.containsKey('3'), isTrue);

      reloj = reloj.add(const Duration(seconds: 6));
      await ctrl.actualizarPosicion(posLejos);
      expect(ctrl.primerAvistamiento.containsKey('3'), isFalse);

      // Vuelve a entrar en rango en t=7s -> no debe contar desde t=0s
      reloj = reloj.add(const Duration(seconds: 1));
      await ctrl.actualizarPosicion(posCerca);
      expect(registros, isEmpty);

      // En t=11s (solo 4s desde el reingreso) tampoco debe registrar
      reloj = reloj.add(const Duration(seconds: 4));
      await ctrl.reEvaluarConUltimaPosicion();
      expect(registros, isEmpty);

      // En t=17s (10s desde el reingreso) sí registra
      reloj = reloj.add(const Duration(seconds: 6));
      await ctrl.reEvaluarConUltimaPosicion();
      expect(registros, ['3']);
    });

    test('ignora posiciones mock o con accuracy > 60 m', () async {
      final registros = <String>[];
      final updates = <LatLng>[];

      final ctrl = ProximityAttendanceController(
        asistenciaService: AsistenciaService(distanceFn: pureDistance),
        getBusesActivos: () => {'3': busActivo},
        getViajeIdActivo: () => null,
        isScreenCurrent: () => true,
        onUserLocationUpdated: updates.add,
        onSelectMultipleBuses: (_) async => null,
        dwellDuration: Duration.zero,
        registrarFn: ({required String viajeId}) async {
          registros.add(viajeId);
          return const ResultadoAsistencia(exito: true, mensaje: 'OK');
        },
        mostrarNotifFn: ({
          required String titulo,
          required String cuerpo,
        }) async {},
        incrementarFirestoreFn: (_) async {},
      );
      addTearDown(ctrl.dispose);

      await ctrl.actualizarPosicion(
        makePos(lat: 9.5819, lng: -69.2171, isMocked: true),
      );
      await ctrl.actualizarPosicion(
        makePos(lat: 9.5819, lng: -69.2171, accuracy: 65.0),
      );

      expect(updates, isEmpty);
      expect(registros, isEmpty);
      expect(ctrl.primerAvistamiento, isEmpty);
    });

    test(
      'yaRegistrado y offline omiten notificación e incremento de Firestore',
      () async {
        final notifs = <String>[];
        final increments = <String>[];
        ResultadoAsistencia respuestaActual = const ResultadoAsistencia(
          exito: false,
          yaRegistrado: true,
          mensaje: 'Ya registrado',
        );

        final ctrl = ProximityAttendanceController(
          asistenciaService: AsistenciaService(distanceFn: pureDistance),
          getBusesActivos: () => {'3': busActivo},
          getViajeIdActivo: () => null,
          isScreenCurrent: () => true,
          onUserLocationUpdated: (_) {},
          onSelectMultipleBuses: (_) async => null,
          dwellDuration: Duration.zero,
          registrarFn: ({required String viajeId}) async => respuestaActual,
          mostrarNotifFn: ({
            required String titulo,
            required String cuerpo,
          }) async {
            notifs.add(cuerpo);
          },
          incrementarFirestoreFn: (viajeId) async {
            increments.add(viajeId);
          },
        );
        addTearDown(ctrl.dispose);

        await ctrl.actualizarPosicion(makePos(lat: 9.5819, lng: -69.2171));
        expect(notifs, isEmpty);
        expect(increments, isEmpty);

        // Limpiar cooldown mock para probar respuesta offline
        SharedPreferences.setMockInitialValues({});
        respuestaActual = const ResultadoAsistencia(
          exito: true,
          offline: true,
          mensaje: 'Guardado offline',
        );
        await ctrl.actualizarPosicion(makePos(lat: 9.5819, lng: -69.2171));
        expect(notifs, isEmpty);
        expect(increments, isEmpty);
      },
    );
  });
}
