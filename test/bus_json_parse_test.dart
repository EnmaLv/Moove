import 'package:flutter_test/flutter_test.dart';

import 'package:moove/modules/Bus/model/asistencia_pasajero_model.dart';
import 'package:moove/modules/Bus/model/bus_brand_model.dart';
import 'package:moove/modules/Bus/model/bus_fuel_type_model.dart';
import 'package:moove/modules/Bus/model/bus_model.dart';
import 'package:moove/modules/Bus/model/bus_vehicle_model.dart';
import 'package:moove/modules/Bus/model/bus_viaje_model.dart';
import 'package:moove/modules/Bus/utils/json_parse.dart';

void main() {
  group('JsonParse', () {
    test('toInt and toIntOrNull handle ints, nums, strings, and invalid values', () {
      expect(JsonParse.toInt(42), 42);
      expect(JsonParse.toInt(42.9), 42);
      expect(JsonParse.toInt(' 15 '), 15);
      expect(JsonParse.toInt('12.7'), 12);
      expect(JsonParse.toInt(''), 0);
      expect(JsonParse.toInt('abc', fallback: -1), -1);
      expect(JsonParse.toInt(null, fallback: 7), 7);

      expect(JsonParse.toIntOrNull(null), isNull);
      expect(JsonParse.toIntOrNull(''), isNull);
      expect(JsonParse.toIntOrNull('not-a-number'), isNull);
      expect(JsonParse.toIntOrNull('99'), 99);
    });

    test('toDouble handles numbers, commas, dots, and invalid values', () {
      expect(JsonParse.toDouble(10), 10.0);
      expect(JsonParse.toDouble(3.5), 3.5);
      expect(JsonParse.toDouble(' 12.25 '), 12.25);
      expect(JsonParse.toDouble('12,5'), 12.5);
      expect(JsonParse.toDouble('', fallback: 1.5), 1.5);
      expect(JsonParse.toDouble('bad', fallback: 2.0), 2.0);
      expect(JsonParse.toDouble(null), 0.0);
    });

    test('toBool handles booleans, ints, and strings', () {
      expect(JsonParse.toBool(true), isTrue);
      expect(JsonParse.toBool(1), isTrue);
      expect(JsonParse.toBool('1'), isTrue);
      expect(JsonParse.toBool('TRUE'), isTrue);
      expect(JsonParse.toBool(false), isFalse);
      expect(JsonParse.toBool(0), isFalse);
      expect(JsonParse.toBool('0'), isFalse);
      expect(JsonParse.toBool(null), isFalse);
    });

    test('asMap safely handles valid maps, dynamic maps, and non-map values', () {
      expect(JsonParse.asMap({'a': 1}), {'a': 1});
      expect(JsonParse.asMap(<dynamic, dynamic>{'b': 'ok'}), {'b': 'ok'});
      expect(JsonParse.asMap(const []), isEmpty);
      expect(JsonParse.asMap(null), isEmpty);
      expect(JsonParse.asMap('invalid'), isEmpty);
    });

    test('formatError strips Exception prefix only at start', () {
      expect(
        JsonParse.formatError(Exception('Error de red')),
        'Error de red',
      );
      expect(
        JsonParse.formatError('Mensaje directo'),
        'Mensaje directo',
      );
    });
  });

  group('Bus model fromJson safety', () {
    test('ResultadoAsistencia handles empty list data, string ints, and YA_REGISTRADO', () {
      final listDataResult = ResultadoAsistencia.fromJson({
        'success': true,
        'message': 'Registrado',
        'data': <dynamic>[],
      });
      expect(listDataResult.exito, isTrue);
      expect(listDataResult.nombre, isNull);
      expect(listDataResult.pasajerosTotal, isNull);
      expect(listDataResult.yaRegistrado, isFalse);

      final stringTotalResult = ResultadoAsistencia.fromJson({
        'success': false,
        'code': 'YA_REGISTRADO',
        'message': 'Ya abordó',
        'data': {
          'nombres_per': 'Ana Pérez',
          'total_pasajeros_vjt': '24',
        },
      });
      expect(stringTotalResult.exito, isFalse);
      expect(stringTotalResult.yaRegistrado, isTrue);
      expect(stringTotalResult.nombre, 'Ana Pérez');
      expect(stringTotalResult.pasajerosTotal, 24);
    });

    test('BusMarca parses alternate keys and malformed ids without throwing', () {
      final marca = BusMarca.fromJson({
        'id_mav': '12',
        'nombre_mav': 'Yutong',
        'status_id': 1,
      });
      expect(marca.id, 12);
      expect(marca.nombre, 'Yutong');
      expect(marca.estado, isTrue);

      final malformed = BusMarca.fromJson({'id': 'bad', 'estado': 0});
      expect(malformed.id, 0);
      expect(malformed.nombre, '');
      expect(malformed.estado, isFalse);
    });

    test('BusTipoCombustible parses _tcb keys and defaults', () {
      final fuel = BusTipoCombustible.fromJson({
        'id_tcb': 3,
        'nombre_tcb': 'Diésel',
        'status_id': '1',
      });
      expect(fuel.id, 3);
      expect(fuel.nombre, 'Diésel');
      expect(fuel.descripcion, 'Ninguna');
      expect(fuel.estado, isTrue);
    });

    test('BusModelo extracts nested marca id and name safely', () {
      final modelo = BusModelo.fromJson({
        'id_mov': '5',
        'nombre_mov': 'ZK6122',
        'status_id': 1,
        'marca_vehiculo': {'id_mav': '2', 'nombre_mav': 'Yutong'},
      });
      expect(modelo.id, 5);
      expect(modelo.marcaId, 2);
      expect(modelo.marcaNombre, 'Yutong');
      expect(modelo.nombre, 'ZK6122');
      expect(modelo.estado, isTrue);
    });

    test('BusVehiculo parses _vtr keys, string numbers, and non-map relations', () {
      final vehiculo = BusVehiculo.fromJson({
        'id_vtr': '10',
        'placa_vtr': 'AB123CD',
        'anio_vtr': '2022',
        'color_vtr': 'Rojo',
        'peso_vtr': '8500',
        'capacidad_pasajeros_vtr': '45',
        'cantidad_cilindros_vtr': '6',
        'capacidad_tanque_litros_vtr': '200.5',
        'consumo_urbano_vtr': '0.35',
        'km_actual_vtr': '12000',
        'km_proximo_mantenimiento_vtr': '15000',
        'conductor_use_id': '9',
        'status_id': 1,
        'estado_operativo_vtr': 'disponible',
        'modelo_vehiculo': {
          'id_mov': 4,
          'nombre_mov': 'Coaster',
          'marca': {'nombre': 'Toyota'},
        },
        'tipo_combustible': <dynamic>[],
        'sede': {'id_sed': '3', 'nombre_sed': 'UPTP'},
      });

      expect(vehiculo.id, 10);
      expect(vehiculo.placa, 'AB123CD');
      expect(vehiculo.modeloId, 4);
      expect(vehiculo.modeloNombre, 'Coaster');
      expect(vehiculo.marcaNombre, 'Toyota');
      expect(vehiculo.anio, 2022);
      expect(vehiculo.cantidadPasajeros, 45);
      expect(vehiculo.capacidadTanqueLitros, 200.5);
      expect(vehiculo.consumoLitrosKm, 0.35);
      expect(vehiculo.conductorId, 9);
      expect(vehiculo.sedeId, 3);
      expect(vehiculo.sedeNombre, 'UPTP');
      expect(vehiculo.combustibleNombre, 'Desconocido');
      expect(vehiculo.activo, isTrue);
    });

    test('BusViaje parses nested relations and tolerates list/null fields', () {
      final viaje = BusViaje.fromJson({
        'id_vjt': '77',
        'turno_vjt': 'Mañana',
        'estado_viaje_vjt': 'en_curso',
        'vehiculo_transporte': {'placa_vtr': 'AB123CD'},
        'ruta_transporte': {'nombre_rtr': 'Ruta Centro'},
        'conductor': {
          'usuario': {
            'persona': {'nombres_per': 'Carlos Ruiz'},
          },
        },
      });
      expect(viaje.id, 77);
      expect(viaje.turno, 'Mañana');
      expect(viaje.enCurso, isTrue);
      expect(viaje.vehiculoPlaca, 'AB123CD');
      expect(viaje.rutaNombre, 'Ruta Centro');
      expect(viaje.conductorNombre, 'Carlos Ruiz');

      final malformed = BusViaje.fromJson({
        'id': 'invalid',
        'vehiculo': <dynamic>[],
        'ruta': null,
        'conductor': 'bad',
      });
      expect(malformed.id, 0);
      expect(malformed.programado, isTrue);
      expect(malformed.vehiculoPlaca, isNull);
    });
  });
}
