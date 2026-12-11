import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import 'api_service.dart';
import 'local_database.dart';

class SyncService {
  static final SyncService instance = SyncService._();

  SyncService._();

  static const int _maxAttempts = 10;

  final Uuid _uuid = const Uuid();

  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  bool _syncing = false;
  bool _initialized = false;

  Future<void> initialize() async {
    if (kIsWeb) return;
    if (_initialized) return;
    _initialized = true;

    _connectivitySubscription = Connectivity().onConnectivityChanged.listen((
      results,
    ) {
      if (results.any((result) => result != ConnectivityResult.none)) {
        unawaited(flush());
      }
    });

    final current = await Connectivity().checkConnectivity();

    if (current.any((result) => result != ConnectivityResult.none)) {
      unawaited(flush());
    }
  }

  Future<String> enqueue({
    required String type,
    required String endpoint,
    required Map<String, dynamic> payload,
  }) async {
    if (kIsWeb) return '';
    final db = await LocalDatabase.database;

    final localId = _uuid.v4();

    final finalPayload = {...payload, 'local_id': localId};

    await db.insert('sync_queue', {
      'local_id': localId,
      'type': type,
      'endpoint': endpoint,
      'payload': jsonEncode(finalPayload),
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'attempts': 0,
      'last_error': null,
    });

    return localId;
  }

  Future<int> pendingCount() async {
    if (kIsWeb) return 0;
    final db = await LocalDatabase.database;

    final result = await db.rawQuery(
      'SELECT COUNT(*) AS total FROM sync_queue',
    );

    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<void> flush() async {
    if (kIsWeb) return;
    if (_syncing) return;

    _syncing = true;

    try {
      final db = await LocalDatabase.database;
      final attemptedIds = <int>{};

      while (true) {
        final rows = await db.query(
          'sync_queue',
          orderBy: 'created_at ASC, id ASC',
        );

        final pendingRows = rows
            .where((row) => !attemptedIds.contains(row['id'] as int))
            .toList();
        if (pendingRows.isEmpty) break;

        var shouldStop = false;

        for (final row in pendingRows) {
          final localDbId = row['id'] as int;
          final endpoint = row['endpoint'] as String;
          final type = row['type'] as String;
          final currentAttempts = row['attempts'] as int? ?? 0;

          if (currentAttempts >= _maxAttempts) {
            await db.delete(
              'sync_queue',
              where: 'id = ?',
              whereArgs: [localDbId],
            );
            debugPrint(
              'Sync [$type] eliminado por superar $_maxAttempts intentos.',
            );
            continue;
          }

          Map<String, dynamic> payload;
          try {
            final decoded = jsonDecode(row['payload'] as String);
            if (decoded is! Map<String, dynamic>) {
              throw const FormatException('Payload no es un objeto JSON');
            }
            payload = decoded;
          } catch (e) {
            await db.delete(
              'sync_queue',
              where: 'id = ?',
              whereArgs: [localDbId],
            );
            debugPrint('Sync [$type] corrupto eliminado de cola: $e');
            continue;
          }

          final response = await ApiService.post(endpoint, payload);
          final statusCode = response['statusCode'] as int? ?? 0;
          debugPrint(
            'Sync [$type] -> Status: $statusCode | Resp: ${response['message']}',
          );

          final success = statusCode >= 200 && statusCode < 300;
          final alreadyRegistered =
              type == 'asistencia' &&
              statusCode == 409 &&
              response['code'] == 'YA_REGISTRADO';

          if (success || alreadyRegistered || statusCode == 422) {
            await db.delete(
              'sync_queue',
              where: 'id = ?',
              whereArgs: [localDbId],
            );
            if (statusCode == 422) {
              debugPrint(
                'Item eliminado de cola por error no recuperable (422): ${response['message']}',
              );
            }
            continue;
          }

          if (statusCode == 0 || statusCode == 401 || statusCode == 403) {
            shouldStop = true;
            break;
          }

          final nextAttempts = currentAttempts + 1;
          if (nextAttempts >= _maxAttempts) {
            await db.delete(
              'sync_queue',
              where: 'id = ?',
              whereArgs: [localDbId],
            );
            debugPrint(
              'Sync [$type] eliminado tras $_maxAttempts intentos fallidos ($statusCode).',
            );
            continue;
          }

          await db.update(
            'sync_queue',
            {
              'attempts': nextAttempts,
              'last_error': response['message']?.toString(),
            },
            where: 'id = ?',
            whereArgs: [localDbId],
          );
          attemptedIds.add(localDbId);

          if (type == 'gps' && response['code'] == 'VIAJE_NO_ACTIVO') {
            shouldStop = true;
            break;
          }
        }

        if (shouldStop) break;
      }
    } finally {
      _syncing = false;
    }
  }

  Future<void> dispose() async {
    await _connectivitySubscription?.cancel();
    _connectivitySubscription = null;
    _initialized = false;
  }
}
