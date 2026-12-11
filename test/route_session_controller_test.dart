import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:moove/modules/Map/controllers/route_session_controller.dart';
import 'package:moove/modules/Map/models/bus_model.dart';
import 'package:moove/modules/Map/models/parada_mapa.dart';

void main() {
  const geo = Distance();

  double pureDistance(LatLng a, LatLng b) {
    return geo.as(LengthUnit.Meter, a, b);
  }

  /// Genera una línea recta norte-sur o este-oeste en Acarigua (~111m cada 0.001°).
  List<LatLng> generarLineaRecta({
    required LatLng inicio,
    required double deltaLatPorPaso,
    required double deltaLngPorPaso,
    required int pasos,
  }) {
    return List.generate(
      pasos,
      (i) => LatLng(
        inicio.latitude + deltaLatPorPaso * i,
        inicio.longitude + deltaLngPorPaso * i,
      ),
    );
  }

  group('RouteSessionController - puntoMasCercano', () {
    test('mantiene indicePuntoActual en 0 cuando está fuera de ruta (>80 m)', () {
      final ctrl = RouteSessionController(distanceFn: pureDistance);
      final ruta = generarLineaRecta(
        inicio: const LatLng(9.5470, -69.1925),
        deltaLatPorPaso: 0.0001, // ~11.1 m por punto
        deltaLngPorPaso: 0.0,
        pasos: 60,
      );
      ctrl.iniciarSesion(
        viajeId: '1',
        kmInicio: 100,
        paradas: const [
          ParadaMapa(punto: LatLng(9.5530, -69.1925), nombre: 'Parada Fin'),
        ],
        rutaCalles: ruta,
      );

      // Posición ~1 km al oeste (fuera de ruta)
      const posLejos = LatLng(9.5500, -69.2025);
      expect(ctrl.puntoMasCercano(posLejos), 0);

      final res = ctrl.actualizarPosicion(posLejos, accuracy: 10);
      expect(ctrl.indicePuntoActual, 0);
      expect(res.distanciaMinima, greaterThan(80.0));
      expect(res.debeRecalcular, isTrue);
    });

    test('avanza sobre la polilínea cuando el bus circula en ruta', () {
      final ctrl = RouteSessionController(distanceFn: pureDistance);
      final ruta = generarLineaRecta(
        inicio: const LatLng(9.5470, -69.1925),
        deltaLatPorPaso: 0.0001, // ~11.1 m
        deltaLngPorPaso: 0.0,
        pasos: 30,
      );
      ctrl.iniciarSesion(
        viajeId: '1',
        kmInicio: 100,
        paradas: const [
          ParadaMapa(punto: LatLng(9.5500, -69.1925), nombre: 'Parada Fin'),
        ],
        rutaCalles: ruta,
      );

      final res = ctrl.actualizarPosicion(ruta[12], accuracy: 8);
      expect(res.cambioIndice, isTrue);
      expect(ctrl.indicePuntoActual, 12);
      expect(res.debeRecalcular, isFalse);
    });

    test('no salta al tramo de retorno en una ruta circular', () {
      final ctrl = RouteSessionController(distanceFn: pureDistance);
      // Ida hacia el norte: puntos 0..59 (cada ~11.1 m -> ~655 m)
      final ida = generarLineaRecta(
        inicio: const LatLng(9.5400, -69.1925),
        deltaLatPorPaso: 0.0001,
        deltaLngPorPaso: 0.0,
        pasos: 60,
      );
      // Desvío al este y retorno paralelo al sur por la misma avenida (~10 m al este)
      final retorno = generarLineaRecta(
        inicio: const LatLng(9.5460, -69.1924),
        deltaLatPorPaso: -0.0001,
        deltaLngPorPaso: 0.0,
        pasos: 60,
      );
      final rutaCircular = [...ida, ...retorno];

      ctrl.iniciarSesion(
        viajeId: '2',
        kmInicio: 50,
        paradas: const [
          ParadaMapa(punto: LatLng(9.5460, -69.1925), nombre: 'Norte'),
          ParadaMapa(punto: LatLng(9.5400, -69.1924), nombre: 'Retorno'),
        ],
        rutaCalles: rutaCircular,
      );

      // Simulamos salto de GPS >40 puntos sobre el tramo de ida (índice 50)
      // Aunque el punto 69 del retorno esté prácticamente a la misma distancia,
      // debe hacer snap al primer clúster coincidente (ida, ~50) y cortar.
      final snapped = ctrl.puntoMasCercano(ida[50]);
      expect(snapped, lessThan(60));
      expect(snapped, greaterThanOrEqualTo(48));
    });
  });

  group('RouteSessionController - Recálculo dinámico off-route', () {
    test(
      'recalcula cuando supera 75m off-route, conserva historial y respeta cooldown de 15s',
      () async {
        DateTime reloj = DateTime(2026, 12, 10, 12, 0, 0);
        final llamadasOsrm = <List<LatLng>>[];

        final ctrl = RouteSessionController(
          nowFn: () => reloj,
          distanceFn: pureDistance,
          obtenerRutaFn: (waypoints) async {
            llamadasOsrm.add(waypoints);
            return [
              waypoints.first,
              LatLng(
                waypoints.first.latitude + 0.0005,
                waypoints.first.longitude,
              ),
              ...waypoints.sublist(1),
            ];
          },
        );

        final rutaInicial = generarLineaRecta(
          inicio: const LatLng(9.5470, -69.1925),
          deltaLatPorPaso: 0.0001,
          deltaLngPorPaso: 0.0,
          pasos: 30,
        );
        const parada1 = LatLng(9.5520, -69.1925);
        const parada2 = LatLng(9.5560, -69.1925);

        ctrl.iniciarSesion(
          viajeId: '99',
          kmInicio: 200,
          paradas: const [
            ParadaMapa(punto: parada1, nombre: 'P1'),
            ParadaMapa(punto: parada2, nombre: 'P2'),
          ],
          rutaCalles: rutaInicial,
        );

        // Avanza hasta punto 10 en ruta
        ctrl.actualizarPosicion(rutaInicial[10], accuracy: 8);
        expect(ctrl.indicePuntoActual, 10);

        // Se desvía ~400 m hacia el este (4 cuadras)
        const posDesviada = LatLng(9.5480, -69.1885);
        final resDesvio = ctrl.actualizarPosicion(posDesviada, accuracy: 12);
        expect(resDesvio.debeRecalcular, isTrue);

        final recalculado = await ctrl.recalcularSiDesviado(
          posDesviada,
          distanciaMinima: resDesvio.distanciaMinima,
          accuracy: 12,
        );
        expect(recalculado, isTrue);
        expect(llamadasOsrm.length, 1);
        expect(llamadasOsrm.first, [posDesviada, parada1, parada2]);
        expect(ctrl.historialRecorrido.length, 10);
        expect(ctrl.indicePuntoActual, 0);
        expect(ctrl.rutaCalles.first, posDesviada);

        final polylines = ctrl.construirPolylines(const Color(0xFFB71C1C));
        expect(polylines.length, 2); // nueva ruta translúcida + historial sólido

        // Dentro del cooldown de 15s (han pasado 10s), NO debe recalcular
        reloj = reloj.add(const Duration(seconds: 10));
        const posDesviada2 = LatLng(9.5485, -69.1850);
        final resCooldown = ctrl.actualizarPosicion(
          posDesviada2,
          accuracy: 10,
        );
        expect(resCooldown.debeRecalcular, isFalse);

        // Después de 15s, SÍ puede recalcular de nuevo
        reloj = reloj.add(const Duration(seconds: 6));
        final resDespues = ctrl.actualizarPosicion(
          posDesviada2,
          accuracy: 10,
        );
        expect(resDespues.debeRecalcular, isTrue);
        final recalculado2 = await ctrl.recalcularSiDesviado(
          posDesviada2,
          distanciaMinima: resDespues.distanciaMinima,
          accuracy: 10,
        );
        expect(recalculado2, isTrue);
        expect(llamadasOsrm.length, 2);
      },
    );

    test('no recalcula si precisión > 50m o distancia a parada > 50km', () {
      final ctrl = RouteSessionController(distanceFn: pureDistance);
      ctrl.iniciarSesion(
        viajeId: '100',
        kmInicio: 0,
        paradas: const [
          ParadaMapa(punto: LatLng(9.5520, -69.1925), nombre: 'P1'),
        ],
        rutaCalles: const [
          LatLng(9.5470, -69.1925),
          LatLng(9.5520, -69.1925),
        ],
      );

      // Baja precisión GPS
      expect(
        ctrl.debeRecalcularRuta(
          const LatLng(9.5480, -69.1885),
          distanciaMinima: 300,
          accuracy: 80,
        ),
        isFalse,
      );

      // GPS remoto (Mountain View vs Venezuela)
      expect(
        ctrl.debeRecalcularRuta(
          const LatLng(37.4219, -122.0840),
          distanciaMinima: 5000000,
          accuracy: 5,
        ),
        isFalse,
      );
    });
  });

  group('RouteSessionController - Paradas y finalización', () {
    test('avanza checkpoints dentro de 45m y marca rutaCompletada al final', () {
      final ctrl = RouteSessionController(distanceFn: pureDistance);
      const p1 = LatLng(9.5470, -69.1925);
      const p2 = LatLng(9.5500, -69.1925);

      ctrl.iniciarSesion(
        viajeId: '7',
        kmInicio: 10,
        paradas: const [
          ParadaMapa(punto: p1, nombre: 'P1'),
          ParadaMapa(punto: p2, nombre: 'P2'),
        ],
        rutaCalles: const [p1, p2],
      );

      expect(ctrl.rutaCompletada, isFalse);
      // A ~100 m de P1: no avanza
      expect(
        ctrl.actualizarProgresoPorParadas(const LatLng(9.5460, -69.1925)),
        isFalse,
      );
      expect(ctrl.indiceParadaObjetivo, 0);

      // A ~20 m de P1: avanza a P2
      expect(
        ctrl.actualizarProgresoPorParadas(const LatLng(9.54715, -69.1925)),
        isTrue,
      );
      expect(ctrl.indiceParadaObjetivo, 1);
      expect(ctrl.rutaCompletada, isFalse);

      // Llega a P2: rutaCompletada
      expect(ctrl.actualizarProgresoPorParadas(p2), isTrue);
      expect(ctrl.rutaCompletada, isTrue);
    });

    test('estimarParadaObjetivoInicial retorna 0 si origen está > 500m', () {
      final ctrl = RouteSessionController(distanceFn: pureDistance);
      const paradas = [
        ParadaMapa(punto: LatLng(9.5470, -69.1925), nombre: 'P1'),
        ParadaMapa(punto: LatLng(9.5500, -69.1925), nombre: 'P2'),
      ];

      expect(
        ctrl.estimarParadaObjetivoInicial(
          const LatLng(37.4219, -122.0840),
          paradas,
        ),
        0,
      );
      expect(
        ctrl.estimarParadaObjetivoInicial(
          const LatLng(9.5470, -69.1925),
          paradas,
        ),
        1,
      );
    });
  });

  group('BusEnMapa.tryFromFirestore', () {
    test('rechaza documentos sin coordenadas o en (0.0, 0.0)', () {
      expect(
        BusEnMapa.tryFromFirestore('1', {'en_movimiento': false}),
        isNull,
      );
      expect(
        BusEnMapa.tryFromFirestore('1', {'latitud': 0.0, 'longitud': 0.0}),
        isNull,
      );
      expect(
        BusEnMapa.tryFromFirestore('1', {'latitud': 'invalid', 'longitud': -69.2}),
        isNull,
      );
    });

    test('parsea correctamente documento Firestore válido', () {
      final bus = BusEnMapa.tryFromFirestore('42', {
        'placa': 'AB123CD',
        'ruta_nombre': 'Sede Principal',
        'latitud': 9.547,
        'longitud': -69.1925,
        'en_movimiento': true,
        'pasajeros': 14,
        'heading': 90.5,
      });

      expect(bus, isNotNull);
      expect(bus!.id, '42');
      expect(bus.placa, 'AB123CD');
      expect(bus.rutaNombre, 'Sede Principal');
      expect(bus.posicion.latitude, 9.547);
      expect(bus.posicion.longitude, -69.1925);
      expect(bus.enMovimiento, isTrue);
      expect(bus.pasajeros, 14);
      expect(bus.heading, 90.5);
    });
  });
}
