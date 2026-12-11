import '../utils/json_parse.dart';

class BusViaje {
  final int id;
  final String? turno;
  final String estado;
  final String? fechaInicio;
  final String? vehiculoPlaca;
  final String? rutaNombre;
  final String? conductorNombre;

  const BusViaje({
    required this.id,
    this.turno,
    required this.estado,
    this.fechaInicio,
    this.vehiculoPlaca,
    this.rutaNombre,
    this.conductorNombre,
  });

  factory BusViaje.fromJson(Map<String, dynamic> j) {
    final vehiculo = JsonParse.asMap(j['vehiculo'] ?? j['vehiculo_transporte']);
    final ruta = JsonParse.asMap(
      j['bus_ruta'] ?? j['ruta_transporte'] ?? j['ruta'],
    );
    final conductor = JsonParse.asMap(j['conductor']);
    final usuario = JsonParse.asMap(conductor['usuario']);
    final persona = JsonParse.asMap(
      conductor['persona'] ?? usuario['persona'],
    );

    final rawId = j['id'] ?? j['id_vjt'];
    final rawTurno = j['turno'] ?? j['turno_vjt'];
    final rawEstado = j['estado'] ??
        j['estado_viaje'] ??
        j['estado_viaje_vjt'] ??
        'programado';
    final rawFecha = j['fecha_inicio'] ?? j['fecha_inicio_vjt'];
    final rawPlaca = vehiculo['placa'] ?? vehiculo['placa_vtr'];
    final rawRutaNombre = ruta['nombre'] ?? ruta['nombre_rtr'];
    final rawConductorNombre = persona['nombre_persona'] ??
        persona['nombres_per'] ??
        conductor['nombre'] ??
        conductor['nombre_use'];

    return BusViaje(
      id: JsonParse.toInt(rawId),
      turno: rawTurno?.toString(),
      estado: rawEstado.toString(),
      fechaInicio: rawFecha?.toString(),
      vehiculoPlaca: rawPlaca?.toString(),
      rutaNombre: rawRutaNombre?.toString(),
      conductorNombre: rawConductorNombre?.toString(),
    );
  }

  bool get enCurso => estado == 'en_curso';
  bool get programado => estado == 'programado';
}