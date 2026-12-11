import '../utils/json_parse.dart';

class BusVehiculo {
  final int id;
  final String placa;
  final int modeloId;
  final String modeloNombre;
  final String marcaNombre;
  final int anio;
  final String color;
  final int peso;
  final int cantidadPasajeros;
  final int tipoCombustibleId;
  final String combustibleNombre;
  final int cantidadBocas;
  final double capacidadTanqueLitros;
  final double consumoLitrosKm;
  final double kmActual;
  final double kmProximoMantenimiento;
  final int? conductorId;
  final int sedeId;
  final String sedeNombre;
  final bool activo;
  final String estado;

  const BusVehiculo({
    required this.id,
    required this.placa,
    required this.modeloId,
    required this.modeloNombre,
    required this.marcaNombre,
    required this.anio,
    required this.color,
    required this.peso,
    required this.cantidadPasajeros,
    required this.tipoCombustibleId,
    required this.combustibleNombre,
    required this.cantidadBocas,
    required this.capacidadTanqueLitros,
    required this.consumoLitrosKm,
    required this.kmActual,
    required this.kmProximoMantenimiento,
    this.conductorId,
    required this.sedeId,
    required this.sedeNombre,
    required this.activo,
    required this.estado,
  });

  factory BusVehiculo.fromJson(Map<String, dynamic> j) {
    final modelo = JsonParse.asMap(j['modelo'] ?? j['modelo_vehiculo']);
    final marca = JsonParse.asMap(
      modelo['marca'] ?? modelo['marca_vehiculo'],
    );
    final tipoComb = JsonParse.asMap(j['tipo_combustible']);
    final sede = JsonParse.asMap(j['sede']);

    return BusVehiculo(
      id: JsonParse.toInt(j['id'] ?? j['id_vtr']),
      placa: (j['placa'] ?? j['placa_vtr'] ?? '').toString(),
      modeloId: JsonParse.toInt(
        j['modelo_id'] ?? j['mov_id'] ?? modelo['id'] ?? modelo['id_mov'],
      ),
      modeloNombre:
          (modelo['nombre'] ?? modelo['nombre_mov'] ?? 'Desconocido').toString(),
      marcaNombre: (marca['nombre'] ?? marca['nombre_mav'] ?? '').toString(),
      anio: JsonParse.toInt(j['anio'] ?? j['anio_vtr']),
      color: (j['color'] ?? j['color_vtr'] ?? '').toString(),
      peso: JsonParse.toInt(j['peso'] ?? j['peso_vtr']),
      cantidadPasajeros: JsonParse.toInt(
        j['cantidad_pasajeros'] ?? j['capacidad_pasajeros_vtr'],
      ),
      tipoCombustibleId: JsonParse.toInt(
        j['tipo_combustible_id'] ??
            j['tcb_id'] ??
            tipoComb['id'] ??
            tipoComb['id_tcb'],
      ),
      combustibleNombre:
          (tipoComb['nombre'] ?? tipoComb['nombre_tcb'] ?? 'Desconocido')
              .toString(),
      cantidadBocas: JsonParse.toInt(
        j['cantidad_cilindros'] ?? j['cantidad_cilindros_vtr'],
      ),
      capacidadTanqueLitros: JsonParse.toDouble(
        j['capacidad_tanque_litros'] ?? j['capacidad_tanque_litros_vtr'],
      ),
      consumoLitrosKm: JsonParse.toDouble(
        j['consumo_litros_km'] ?? j['consumo_urbano_vtr'],
      ),
      kmActual: JsonParse.toDouble(j['km_actual'] ?? j['km_actual_vtr']),
      kmProximoMantenimiento: JsonParse.toDouble(
        j['km_proximo_mantenimiento'] ?? j['km_proximo_mantenimiento_vtr'],
      ),
      conductorId: JsonParse.toIntOrNull(
        j['conductor_id'] ?? j['conductor_use_id'],
      ),
      sedeId: JsonParse.toInt(
        j['sede_id'] ?? j['sed_id'] ?? sede['id'] ?? sede['id_sed'],
      ),
      sedeNombre: (sede['nombre'] ?? sede['nombre_sed'] ?? 'Matriz').toString(),
      activo: JsonParse.toBool(j['activo'] ?? j['status_id']),
      estado:
          (j['estado'] ?? j['estado_operativo_vtr'] ?? 'disponible').toString(),
    );
  }

  BusVehiculo copyWith({
    String? placa,
    int? modeloId,
    String? modeloNombre,
    String? marcaNombre,
    int? anio,
    String? color,
    int? peso,
    int? cantidadPasajeros,
    int? tipoCombustibleId,
    String? combustibleNombre,
    int? cantidadBocas,
    double? capacidadTanqueLitros,
    double? consumoLitrosKm,
    double? kmActual,
    double? kmProximoMantenimiento,
    int? sedeId,
    String? sedeNombre,
    bool? activo,
    String? estado,
  }) {
    return BusVehiculo(
      id: id,
      placa: placa ?? this.placa,
      modeloId: modeloId ?? this.modeloId,
      modeloNombre: modeloNombre ?? this.modeloNombre,
      marcaNombre: marcaNombre ?? this.marcaNombre,
      anio: anio ?? this.anio,
      color: color ?? this.color,
      peso: peso ?? this.peso,
      cantidadPasajeros: cantidadPasajeros ?? this.cantidadPasajeros,
      tipoCombustibleId: tipoCombustibleId ?? this.tipoCombustibleId,
      combustibleNombre: combustibleNombre ?? this.combustibleNombre,
      cantidadBocas: cantidadBocas ?? this.cantidadBocas,
      capacidadTanqueLitros:
          capacidadTanqueLitros ?? this.capacidadTanqueLitros,
      consumoLitrosKm: consumoLitrosKm ?? this.consumoLitrosKm,
      kmActual: kmActual ?? this.kmActual,
      kmProximoMantenimiento:
          kmProximoMantenimiento ?? this.kmProximoMantenimiento,
      conductorId: conductorId,
      sedeId: sedeId ?? this.sedeId,
      sedeNombre: sedeNombre ?? this.sedeNombre,
      activo: activo ?? this.activo,
      estado: estado ?? this.estado,
    );
  }
}