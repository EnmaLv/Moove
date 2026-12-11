import '../utils/json_parse.dart';

class ResultadoAsistencia {
  final bool exito;
  final String mensaje;
  final String? nombre;
  final int? pasajerosTotal;
  final bool yaRegistrado;
  final bool offline;

  const ResultadoAsistencia({
    required this.exito,
    required this.mensaje,
    this.nombre,
    this.pasajerosTotal,
    this.yaRegistrado = false,
    this.offline = false,
  });

  factory ResultadoAsistencia.fromJson(Map<String, dynamic> json) {
    final data = JsonParse.asMap(json['data']);

    final rawTotal =
        data['pasajeros_total'] ??
        data['total_pasajeros'] ??
        data['total_pasajeros_vjt'];

    return ResultadoAsistencia(
      exito: JsonParse.toBool(json['success']),
      mensaje: json['message']?.toString() ?? '',
      nombre: (data['nombre'] ??
              data['nombre_per'] ??
              data['nombres_per'] ??
              data['nombre_persona'])
          ?.toString(),
      pasajerosTotal: JsonParse.toIntOrNull(rawTotal),
      yaRegistrado: json['code'] == 'YA_REGISTRADO',
      offline: JsonParse.toBool(json['offline']),
    );
  }
}