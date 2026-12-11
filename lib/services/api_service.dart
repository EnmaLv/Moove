import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../core/constants/api_routes.dart';
import 'local_database.dart';

class ApiService {
  static http.Client _client = http.Client();
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static const String _sessionCollection = 'sesiones_activas';
  static const Uuid _uuid = Uuid();

  static final StreamController<String> _sessionExpiredController =
      StreamController<String>.broadcast();
  static Stream<String> get onSessionExpired =>
      _sessionExpiredController.stream;
  static bool _handlingSessionExpiry = false;
  static bool _hasActiveToken = false;
  static String? _localSessionId;
  static String? _watchingUserId;
  static StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _sessionWatcherSub;

  static bool get hasActiveToken => _hasActiveToken;

  static const String _sessionExpiredMessage =
      'Tu sesión expiró o se inició en otro dispositivo. Inicia sesión nuevamente.';
  static const String _otherDeviceSessionMessage =
      'Se inició sesión con tu cuenta en otro dispositivo. Esta sesión fue cerrada.';

  @visibleForTesting
  static void resetForTest({http.Client? client}) {
    _handlingSessionExpiry = false;
    _hasActiveToken = false;
    _localSessionId = null;
    _watchingUserId = null;
    if (client != null) {
      _client = client;
    }
  }

  @visibleForTesting
  static Future<void> handleRemoteSessionIdForTest(String? remoteSessionId) =>
      _handleRemoteSessionId(remoteSessionId);

  static Future<String?> _getToken() async {
    try {
      final token = await _secureStorage.read(key: 'token');
      if (token != null && token.isNotEmpty) {
        _hasActiveToken = true;
        return token;
      }
    } catch (e) {
      debugPrint('Error leyendo token seguro: $e');
    }

    final prefs = await SharedPreferences.getInstance();
    final legacyToken = prefs.getString('token');
    if (legacyToken != null && legacyToken.isNotEmpty) {
      try {
        await _secureStorage.write(key: 'token', value: legacyToken);
      } catch (e) {
        debugPrint('Error migrando token a almacenamiento seguro: $e');
      }
      await prefs.remove('token');
      _hasActiveToken = true;
      return legacyToken;
    }
    _hasActiveToken = false;
    return null;
  }

  static Future<String?> _getSessionId() async {
    if (_localSessionId != null && _localSessionId!.isNotEmpty) {
      return _localSessionId;
    }
    try {
      final stored = await _secureStorage.read(key: 'session_id');
      if (stored != null && stored.isNotEmpty) {
        _localSessionId = stored;
        return stored;
      }
    } catch (e) {
      debugPrint('Error leyendo session_id seguro: $e');
    }
    return null;
  }

  static Future<Map<String, String>> _headers() async {
    final token = await _getToken();
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  static Future<void> _triggerSessionExpired(String message) async {
    if (!_handlingSessionExpiry) {
      _handlingSessionExpiry = true;
      await clearLocalSession();
      _sessionExpiredController.add(message);
    }
  }

  static Future<void> _handleRemoteSessionId(String? remoteSessionId) async {
    final localSessionId = await _getSessionId();
    if (remoteSessionId != null &&
        remoteSessionId.isNotEmpty &&
        localSessionId != null &&
        localSessionId.isNotEmpty &&
        remoteSessionId != localSessionId) {
      await _triggerSessionExpired(_otherDeviceSessionMessage);
    }
  }

  static Future<void> startSessionWatcher(String userId) async {
    if (userId.isEmpty || Firebase.apps.isEmpty) return;
    if (_watchingUserId == userId && _sessionWatcherSub != null) return;

    await stopSessionWatcher();
    _watchingUserId = userId;

    try {
      _sessionWatcherSub = FirebaseFirestore.instance
          .collection(_sessionCollection)
          .doc(userId)
          .snapshots()
          .listen(
            (snapshot) {
              if (!snapshot.exists || snapshot.metadata.hasPendingWrites) {
                return;
              }
              final remoteSessionId = snapshot.data()?['session_id']
                  ?.toString();
              unawaited(_handleRemoteSessionId(remoteSessionId));
            },
            onError: (Object e) {
              debugPrint('Error en watcher de sesión: $e');
            },
          );
    } catch (e) {
      _watchingUserId = null;
      debugPrint('No se pudo iniciar watcher de sesión: $e');
    }
  }

  static Future<void> stopSessionWatcher() async {
    await _sessionWatcherSub?.cancel();
    _sessionWatcherSub = null;
    _watchingUserId = null;
  }

  static Future<void> clearLocalSession({bool clearSyncQueue = true}) async {
    await stopSessionWatcher();
    _hasActiveToken = false;
    _localSessionId = null;

    try {
      await _secureStorage.delete(key: 'token');
      await _secureStorage.delete(key: 'session_id');
    } catch (e) {
      debugPrint('Error eliminando credenciales seguras: $e');
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
    await prefs.remove('usuario');
    await prefs.remove('roles');
    await prefs.remove('modulos');

    if (clearSyncQueue) {
      try {
        await LocalDatabase.instance.clearSyncQueue();
      } catch (e) {
        debugPrint('Error limpiando cola local: $e');
      }
    }
  }

  static bool _isJwtExpired(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return false;
      final normalized = base64Url.normalize(parts[1]);
      final payloadStr = utf8.decode(base64Url.decode(normalized));
      final payload = jsonDecode(payloadStr);
      if (payload is Map<String, dynamic> && payload['exp'] is num) {
        final expSeconds = (payload['exp'] as num).toInt();
        final nowSeconds =
            DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
        return nowSeconds >= expSeconds;
      }
    } catch (_) {
      return false;
    }
    return false;
  }

  static Future<bool> validateSession({bool notifyOnExpiry = false}) async {
    try {
      final token = await _getToken();
      final prefs = await SharedPreferences.getInstance();
      final usuarioStr = prefs.getString('usuario');
      final rolesStr = prefs.getString('roles');

      if (token == null ||
          token.isEmpty ||
          usuarioStr == null ||
          rolesStr == null) {
        return false;
      }

      final usuario = jsonDecode(usuarioStr);
      final roles = jsonDecode(rolesStr);
      if (usuario is! Map<String, dynamic> || roles is! List) {
        if (notifyOnExpiry) {
          await _triggerSessionExpired(_sessionExpiredMessage);
        } else {
          await clearLocalSession();
        }
        return false;
      }

      if (_isJwtExpired(token)) {
        if (notifyOnExpiry) {
          await _triggerSessionExpired(_sessionExpiredMessage);
        } else {
          await clearLocalSession();
        }
        return false;
      }

      final userId = usuario['id']?.toString();

      try {
        final response = await _client
            .get(
              Uri.parse('$kBaseUrl/paradas'),
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
                'Authorization': 'Bearer $token',
              },
            )
            .timeout(const Duration(seconds: 8));

        if (response.statusCode == 401) {
          if (notifyOnExpiry) {
            await _triggerSessionExpired(_sessionExpiredMessage);
          } else {
            await clearLocalSession();
          }
          return false;
        }
        if (userId != null && userId.isNotEmpty) {
          await startSessionWatcher(userId);
        }
        if (response.statusCode == 200) {
          return true;
        }
        return true;
      } catch (_) {
        // Sin conexión o timeout (statusCode == 0): conservar sesión salvo JWT expirado.
        if (userId != null && userId.isNotEmpty) {
          await startSessionWatcher(userId);
        }
        return true;
      }
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>> _parse(http.Response response) async {
    if (response.statusCode == 401) {
      await _triggerSessionExpired(_sessionExpiredMessage);
      return {
        'statusCode': 401,
        'success': false,
        'sessionExpired': true,
        'message': _sessionExpiredMessage,
      };
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        return {'statusCode': response.statusCode, ...decoded};
      }
    } catch (_) {}

    return {
      'statusCode': response.statusCode,
      'success': false,
      'message': 'Error al procesar la respuesta del servidor.',
    };
  }

  static Map<String, dynamic> _connectionError(Object e) => {
    'statusCode': 0,
    'success': false,
    'message': 'Error de conexión. Verifica tu red.',
  };

  static Future<Map<String, dynamic>> login(
    String identifier,
    String password,
  ) async {
    try {
      final response = await _client
          .post(
            Uri.parse('$kBaseUrl/auth/login'),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            // El backend sigue esperando el campo "email";
            // internamente valida si es correo o cédula.
            body: jsonEncode({'email': identifier, 'password': password}),
          )
          .timeout(const Duration(seconds: 15));

      dynamic decoded;
      try {
        decoded = jsonDecode(response.body);
      } catch (_) {
        return {
          'statusCode': response.statusCode,
          'success': false,
          'message': 'Error al procesar la respuesta del servidor.',
        };
      }

      if (decoded is! Map<String, dynamic>) {
        return {
          'statusCode': response.statusCode,
          'success': false,
          'message': 'Respuesta inválida del servidor.',
        };
      }

      if (response.statusCode == 200 && decoded['success'] == true) {
        final token = decoded['token'];
        final usuario = decoded['usuario'];
        final roles = decoded['roles'];

        if (token is! String ||
            token.isEmpty ||
            usuario is! Map ||
            roles is! List) {
          return {
            'statusCode': response.statusCode,
            'success': false,
            'message': 'Datos de sesión inválidos.',
          };
        }

        final sessionId = _uuid.v4();
        _localSessionId = sessionId;
        _hasActiveToken = true;
        _handlingSessionExpiry = false;

        await _secureStorage.write(key: 'token', value: token);
        await _secureStorage.write(key: 'session_id', value: sessionId);
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('token');
        await prefs.setString('usuario', jsonEncode(usuario));
        await prefs.setString('roles', jsonEncode(roles));
        await prefs.setString('modulos', jsonEncode(decoded['modulos'] ?? []));

        final userId = usuario['id']?.toString();
        if (userId != null && userId.isNotEmpty) {
          if (Firebase.apps.isNotEmpty) {
            try {
              await FirebaseFirestore.instance
                  .collection(_sessionCollection)
                  .doc(userId)
                  .set({
                    'session_id': sessionId,
                    'updated_at': FieldValue.serverTimestamp(),
                  })
                  .timeout(const Duration(seconds: 5));
            } catch (e) {
              debugPrint('Error registrando sesión activa en Firestore: $e');
            }
          }
          await startSessionWatcher(userId);
        }
      }

      return {'statusCode': response.statusCode, ...decoded};
    } catch (e) {
      debugPrint('Error en login: $e');
      return _connectionError(e);
    }
  }

  static Future<void> logout() async {
    final token = await _getToken();

    if (token != null) {
      try {
        await _client
            .post(
              Uri.parse('$kBaseUrl/auth/logout'),
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
                'Authorization': 'Bearer $token',
              },
            )
            .timeout(const Duration(seconds: 10));
      } catch (_) {}
    }

    await clearLocalSession();
  }

  static Future<Map<String, dynamic>?> getSavedSession() async {
    try {
      final token = await _getToken();
      final prefs = await SharedPreferences.getInstance();
      final usuarioStr = prefs.getString('usuario');
      final rolesStr = prefs.getString('roles');
      if (token != null &&
          token.isNotEmpty &&
          usuarioStr != null &&
          rolesStr != null) {
        final usuario = jsonDecode(usuarioStr);
        final roles = jsonDecode(rolesStr);
        if (usuario is Map<String, dynamic> && roles is List<dynamic>) {
          return {
            'success': true,
            'usuario': usuario,
            'roles': roles,
          };
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  static Future<Map<String, dynamic>> get(String endpoint) async {
    try {
      final response = await _client
          .get(Uri.parse('$kBaseUrl$endpoint'), headers: await _headers())
          .timeout(const Duration(seconds: 15));
      return await _parse(response);
    } catch (e) {
      return _connectionError(e);
    }
  }

  static Future<Map<String, dynamic>> post(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await _client
          .post(
            Uri.parse('$kBaseUrl$endpoint'),
            headers: await _headers(),
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));
      return await _parse(response);
    } catch (e) {
      return _connectionError(e);
    }
  }

  static Future<Map<String, dynamic>> put(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await _client
          .put(
            Uri.parse('$kBaseUrl$endpoint'),
            headers: await _headers(),
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));
      return await _parse(response);
    } catch (e) {
      return _connectionError(e);
    }
  }

  static Future<Map<String, dynamic>> patch(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await _client
          .patch(
            Uri.parse('$kBaseUrl$endpoint'),
            headers: await _headers(),
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));
      return await _parse(response);
    } catch (e) {
      return _connectionError(e);
    }
  }

  static Future<Map<String, dynamic>> delete(String endpoint) async {
    try {
      final response = await _client
          .delete(Uri.parse('$kBaseUrl$endpoint'), headers: await _headers())
          .timeout(const Duration(seconds: 15));
      return await _parse(response);
    } catch (e) {
      return _connectionError(e);
    }
  }
}
