import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'package:moove/modules/auth/login.dart';
import 'package:moove/services/api_service.dart';
import 'package:moove/services/local_database.dart';
import 'package:moove/services/sync_service.dart';
import 'package:moove/widgets/app_bar.dart';

class FakeSyncDatabase extends Fake implements Database {
  final List<Map<String, Object?>> rows = [];
  int _nextId = 1;
  int deleteCount = 0;
  int updateCount = 0;

  @override
  Future<int> insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    final id = _nextId++;
    rows.add({'id': id, ...values});
    return id;
  }

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    return rows.map((row) => Map<String, Object?>.from(row)).toList();
  }

  @override
  Future<int> delete(
    String table, {
    String? where,
    List<Object?>? whereArgs,
  }) async {
    deleteCount++;
    if (where == null) {
      final count = rows.length;
      rows.clear();
      return count;
    }
    if (where == 'id = ?' && whereArgs != null && whereArgs.isNotEmpty) {
      final targetId = whereArgs.first;
      final before = rows.length;
      rows.removeWhere((row) => row['id'] == targetId);
      return before - rows.length;
    }
    return 0;
  }

  @override
  Future<int> update(
    String table,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    updateCount++;
    if (where == 'id = ?' && whereArgs != null && whereArgs.isNotEmpty) {
      final targetId = whereArgs.first;
      var updated = 0;
      for (final row in rows) {
        if (row['id'] == targetId) {
          row.addAll(values);
          updated++;
        }
      }
      return updated;
    }
    return 0;
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    return [
      {'total': rows.length},
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  late Map<String, String> secureStore;
  late FakeSyncDatabase fakeDb;

  setUp(() async {
    secureStore = <String, String>{};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (call) async {
          final args = call.arguments as Map<Object?, Object?>?;
          final key = args?['key']?.toString();
          switch (call.method) {
            case 'read':
              return key != null ? secureStore[key] : null;
            case 'write':
              if (key != null) {
                secureStore[key] = args?['value']?.toString() ?? '';
              }
              return null;
            case 'delete':
              if (key != null) secureStore.remove(key);
              return null;
            case 'deleteAll':
              secureStore.clear();
              return null;
            case 'readAll':
              return Map<String, String>.from(secureStore);
            default:
              return null;
          }
        });

    SharedPreferences.setMockInitialValues({});
    fakeDb = FakeSyncDatabase();
    LocalDatabase.setDatabaseForTest(fakeDb);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
    LocalDatabase.setDatabaseForTest(null);
  });

  group('SyncService.flush', () {
    test(
      '422 deletes row once without fall-through and continues to 200 item',
      () async {
        secureStore['token'] = 'opaque-token';
        final requestedEndpoints = <String>[];

        ApiService.resetForTest(
          client: MockClient((request) async {
            requestedEndpoints.add(request.url.path);
            if (request.url.path.endsWith('/bad')) {
              return http.Response(
                jsonEncode({'success': false, 'message': 'Invalid payload'}),
                422,
              );
            }
            return http.Response(
              jsonEncode({'success': true, 'message': 'OK'}),
              200,
            );
          }),
        );

        await fakeDb.insert('sync_queue', {
          'local_id': 'id-422',
          'type': 'gps',
          'endpoint': '/viajes/1/bad',
          'payload': jsonEncode({'lat': 1.0}),
          'created_at': 1000,
          'attempts': 0,
          'last_error': null,
        });
        await fakeDb.insert('sync_queue', {
          'local_id': 'id-200',
          'type': 'gps',
          'endpoint': '/viajes/1/gps',
          'payload': jsonEncode({'lat': 2.0}),
          'created_at': 2000,
          'attempts': 0,
          'last_error': null,
        });

        await SyncService.instance.flush();

        expect(requestedEndpoints, [
          '/api/viajes/1/bad',
          '/api/viajes/1/gps',
        ]);
        expect(fakeDb.rows, isEmpty);
        expect(fakeDb.deleteCount, 2);
        expect(fakeDb.updateCount, 0);
      },
    );

    test('deletes corrupt JSON poison row and processes remaining queue', () async {
      secureStore['token'] = 'opaque-token';

      ApiService.resetForTest(
        client: MockClient((request) async {
          return http.Response(jsonEncode({'success': true}), 201);
        }),
      );

      await fakeDb.insert('sync_queue', {
        'local_id': 'corrupt',
        'type': 'asistencia',
        'endpoint': '/asistencia',
        'payload': '{not-valid-json',
        'created_at': 1000,
        'attempts': 0,
        'last_error': null,
      });
      await fakeDb.insert('sync_queue', {
        'local_id': 'valid',
        'type': 'asistencia',
        'endpoint': '/asistencia',
        'payload': jsonEncode({'cedula': '12345678'}),
        'created_at': 2000,
        'attempts': 0,
        'last_error': null,
      });

      await SyncService.instance.flush();

      expect(fakeDb.rows, isEmpty);
      expect(fakeDb.deleteCount, 2);
    });

    test('401 aborts flush and clears local session and queue', () async {
      secureStore['token'] = 'expired-token';
      var callCount = 0;

      ApiService.resetForTest(
        client: MockClient((request) async {
          callCount++;
          return http.Response(
            jsonEncode({'message': 'Unauthenticated'}),
            401,
          );
        }),
      );

      await fakeDb.insert('sync_queue', {
        'local_id': 'q-1',
        'type': 'gps',
        'endpoint': '/viajes/1/gps',
        'payload': jsonEncode({'lat': 1.0}),
        'created_at': 1000,
        'attempts': 0,
        'last_error': null,
      });
      await fakeDb.insert('sync_queue', {
        'local_id': 'q-2',
        'type': 'gps',
        'endpoint': '/viajes/1/gps',
        'payload': jsonEncode({'lat': 2.0}),
        'created_at': 2000,
        'attempts': 0,
        'last_error': null,
      });

      await SyncService.instance.flush();

      expect(callCount, 1);
      expect(fakeDb.rows, isEmpty);
      expect(secureStore.containsKey('token'), isFalse);
    });
  });

  group('ApiService session & auth', () {
    test(
      '401 debounces onSessionExpired and login resets expiry state',
      () async {
        secureStore['token'] = 'token-1';
        final events = <String>[];
        final sub = ApiService.onSessionExpired.listen(events.add);

        ApiService.resetForTest(
          client: MockClient((request) async {
            if (request.url.path.endsWith('/auth/login')) {
              return http.Response(
                jsonEncode({
                  'success': true,
                  'token': 'fresh-token',
                  'usuario': {'id': 1, 'nombre': 'Ana'},
                  'roles': ['chofer'],
                  'modulos': [],
                }),
                200,
              );
            }
            return http.Response(jsonEncode({'message': 'Unauthorized'}), 401);
          }),
        );

        await Future.wait([
          ApiService.get('/paradas'),
          ApiService.get('/viajes/hoy'),
        ]);
        await Future<void>.delayed(Duration.zero);

        expect(events.length, 1);
        expect(secureStore.containsKey('token'), isFalse);

        final loginRes = await ApiService.login('ana@uptp.edu.ve', 'secret');
        expect(loginRes['success'], isTrue);
        expect(secureStore['token'], 'fresh-token');

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('token'), isNull);

        await ApiService.get('/paradas');
        await Future<void>.delayed(Duration.zero);
        expect(events.length, 2);

        await sub.cancel();
      },
    );

    test('login does not leak raw exception on non-JSON 502 response', () async {
      ApiService.resetForTest(
        client: MockClient((request) async {
          return http.Response('<html>502 Bad Gateway</html>', 502);
        }),
      );

      final res = await ApiService.login('user', 'pass');
      expect(res['success'], isFalse);
      expect(res['message'], isNot(contains('FormatException')));
      expect(res['message'], isNot(contains('onrender.com')));
    });

    test('validateSession rejects expired JWT locally', () async {
      final header = base64Url.encode(utf8.encode('{"alg":"HS256"}'));
      final payload = base64Url.encode(
        utf8.encode(jsonEncode({'sub': 1, 'exp': 1000})),
      );
      secureStore['token'] = '$header.$payload.sig';

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('usuario', jsonEncode({'id': 1, 'nombre': 'Ana'}));
      await prefs.setString('roles', jsonEncode(['estudiante']));

      var calledNetwork = false;
      ApiService.resetForTest(
        client: MockClient((request) async {
          calledNetwork = true;
          return http.Response('{}', 200);
        }),
      );

      final valid = await ApiService.validateSession();
      expect(valid, isFalse);
      expect(calledNetwork, isFalse);
      expect(secureStore.containsKey('token'), isFalse);
    });

    test(
      'remote session_id mismatch emits onSessionExpired and clears session',
      () async {
        final events = <String>[];
        final sub = ApiService.onSessionExpired.listen(events.add);

        ApiService.resetForTest(
          client: MockClient((request) async {
            return http.Response(
              jsonEncode({
                'success': true,
                'token': 'device-a-token',
                'usuario': {'id': 42, 'nombre': 'Luis'},
                'roles': ['estudiante'],
                'modulos': [],
              }),
              200,
            );
          }),
        );

        final loginRes = await ApiService.login('luis@uptp.edu.ve', 'secret');
        expect(loginRes['success'], isTrue);
        final localSessionId = secureStore['session_id'];
        expect(localSessionId, isNotNull);
        expect(localSessionId, isNotEmpty);

        await fakeDb.insert('sync_queue', {
          'local_id': 'q-session',
          'type': 'asistencia',
          'endpoint': '/asistencia',
          'payload': jsonEncode({'cedula': '11223344'}),
          'created_at': 1000,
          'attempts': 0,
          'last_error': null,
        });

        await ApiService.handleRemoteSessionIdForTest(localSessionId);
        await Future<void>.delayed(Duration.zero);
        expect(events, isEmpty);
        expect(secureStore['token'], 'device-a-token');

        await ApiService.handleRemoteSessionIdForTest('other-device-uuid');
        await Future<void>.delayed(Duration.zero);

        expect(events, [
          'Se inició sesión con tu cuenta en otro dispositivo. Esta sesión fue cerrada.',
        ]);
        expect(secureStore.containsKey('token'), isFalse);
        expect(secureStore.containsKey('session_id'), isFalse);
        expect(fakeDb.rows, isEmpty);

        await sub.cancel();
      },
    );

    test(
      'validateSession with notifyOnExpiry emits onSessionExpired on 401',
      () async {
        secureStore['token'] = 'stale-token';
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'usuario',
          jsonEncode({'id': 7, 'nombre': 'Carlos'}),
        );
        await prefs.setString('roles', jsonEncode(['estudiante']));

        final events = <String>[];
        final sub = ApiService.onSessionExpired.listen(events.add);

        ApiService.resetForTest(
          client: MockClient((request) async {
            return http.Response(jsonEncode({'message': 'Expired'}), 401);
          }),
        );

        final valid = await ApiService.validateSession(notifyOnExpiry: true);
        await Future<void>.delayed(Duration.zero);

        expect(valid, isFalse);
        expect(events.length, 1);
        expect(secureStore.containsKey('token'), isFalse);

        await sub.cancel();
      },
    );
  });

  group('LoginScreen widget', () {
    testWidgets(
      'displays sessionMessage, validates empty inputs, and avoids double submit',
      (tester) async {
        var loginCalls = 0;
        String? capturedPassword;
        final completer = Completer<http.Response>();

        ApiService.resetForTest(
          client: MockClient((request) async {
            loginCalls++;
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            capturedPassword = body['password'] as String?;
            return completer.future;
          }),
        );

        final themeProvider = AppThemeProvider();
        await tester.pumpWidget(
          MaterialApp(
            home: LoginScreen(
              themeProvider: themeProvider,
              sessionMessage: 'Sesión expirada de prueba.',
            ),
          ),
        );

        await tester.pumpAndSettle();
        expect(find.text('Sesión expirada de prueba.'), findsOneWidget);

        await tester.ensureVisible(find.text('Iniciar sesión'));
        await tester.tap(find.text('Iniciar sesión'));
        await tester.pump();
        expect(
          find.text('Por favor completa todos los campos.'),
          findsOneWidget,
        );
        expect(loginCalls, 0);

        final fields = find.byType(TextField);
        await tester.enterText(fields.at(0), 'V-12345678');
        await tester.enterText(fields.at(1), '  clave123  ');

        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();

        expect(loginCalls, 1);
        expect(capturedPassword, '  clave123  ');

        completer.complete(
          http.Response(
            jsonEncode({'success': false, 'message': 'Credenciales inválidas'}),
            401,
          ),
        );
        await tester.pumpAndSettle();
      },
    );
  });
}
