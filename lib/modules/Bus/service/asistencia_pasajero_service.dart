import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../../../services/api_service.dart';
import '../model/asistencia_pasajero_model.dart';
import '../../../services/sync_service.dart';

class AsistenciaPasajeroService {
  static Future<ResultadoAsistencia> registrarPorCedula({
    required String viajeId,
    required String cedula,
    int? busParadaId,
  }) async {
    final encodedViajeId = Uri.encodeComponent(viajeId);
    final endpoint = '/viajes/$encodedViajeId/pasajeros';
    final payload = <String, dynamic>{
      'metodo': 'manual',
      'cedula': cedula,
      'bus_parada_id': ?busParadaId,
    };

    final response = await ApiService.post(endpoint, payload);

    if (response['statusCode'] == 0) {
      await SyncService.instance.enqueue(
        type: 'asistencia',
        endpoint: endpoint,
        payload: payload,
      );

      return const ResultadoAsistencia(
        exito: true,
        offline: true,
        mensaje: 'Asistencia guardada. Se sincronizará cuando vuelva la conexión.',
      );
    }

    final resultado = ResultadoAsistencia.fromJson(response);

    if (resultado.exito && !resultado.yaRegistrado) {
      try {
        await FirebaseFirestore.instance
            .collection('buses_activos')
            .doc(viajeId)
            .update({'pasajeros': FieldValue.increment(1)});
      } catch (e) {
        debugPrint('Error incrementando pasajeros en Firestore: $e');
      }
    }

    return resultado;
  }

  static Future<ResultadoAsistencia> registrarPorProximidad({
    required String viajeId,
  }) async {
    final encodedViajeId = Uri.encodeComponent(viajeId);
    final endpoint = '/viajes/$encodedViajeId/pasajeros';
    final payload = <String, dynamic>{
      'metodo': 'proximidad',
    };

    final response = await ApiService.post(endpoint, payload);

    if (response['statusCode'] == 0) {
      await SyncService.instance.enqueue(
        type: 'asistencia',
        endpoint: endpoint,
        payload: payload,
      );

      return const ResultadoAsistencia(
        exito: true,
        offline: true,
        mensaje: 'Asistencia guardada. Se sincronizará cuando vuelva la conexión.',
      );
    }

    if (response['statusCode'] == 409 && response['code'] == 'YA_REGISTRADO') {
      return ResultadoAsistencia(
        exito: false,
        yaRegistrado: true,
        mensaje: response['message']?.toString() ?? 'Asistencia ya registrada.',
      );
    }

    if (response['success'] == true) {
      return ResultadoAsistencia.fromJson(response);
    }

    return ResultadoAsistencia(
      exito: false,
      mensaje: response['message']?.toString() ?? 'No se pudo registrar la asistencia.',
    );
  }
}