import '../utils/json_parse.dart';

class BusModelo {
  final int id;
  final int marcaId;
  final String marcaNombre;
  final String nombre;
  final bool estado;

  const BusModelo({
    required this.id,
    required this.marcaId,
    required this.marcaNombre,
    required this.nombre,
    required this.estado,
  });

  factory BusModelo.fromJson(Map<String, dynamic> j) {
    final json = JsonParse.asMap(j);
    final idFinal = JsonParse.toInt(json['id'] ?? json['id_mov']);
    var marcaIdFinal = JsonParse.toInt(json['marca_id'] ?? json['mav_id']);
    final nombreFinal =
        json['nombre']?.toString() ?? json['nombre_mov']?.toString() ?? '';
    final estadoFinal = JsonParse.toBool(json['estado'] ?? json['status_id']);

    final marcaMap = JsonParse.asMap(json['marca'] ?? json['marca_vehiculo']);
    final marcaNombreFinal =
        marcaMap['nombre']?.toString() ??
        marcaMap['nombre_mav']?.toString() ??
        '';
    if (marcaIdFinal == 0) {
      marcaIdFinal = JsonParse.toInt(marcaMap['id'] ?? marcaMap['id_mav']);
    }

    return BusModelo(
      id: idFinal,
      marcaId: marcaIdFinal,
      marcaNombre: marcaNombreFinal,
      nombre: nombreFinal,
      estado: estadoFinal,
    );
  }

  BusModelo copyWith({
    String? nombre,
    bool? estado,
    String? marcaNombre,
    int? marcaId,
  }) =>
      BusModelo(
        id: id,
        marcaId: marcaId ?? this.marcaId,
        marcaNombre: marcaNombre ?? this.marcaNombre,
        nombre: nombre ?? this.nombre,
        estado: estado ?? this.estado,
      );
}