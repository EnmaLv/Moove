import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../firebase_options.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (_) {}
  debugPrint('FCM mensaje en segundo plano: ${message.messageId}');
}

class NotificacionesService {
  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();

  static bool _initialized = false;
  static StreamSubscription<RemoteMessage>? _onMessageSub;
  static StreamSubscription<String>? _onTokenRefreshSub;
  static int _notificationCounter = 0;

  static Future<void> inicializar() async {
    if (_initialized) return;
    _initialized = true;

    try {
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      const androidInit = AndroidInitializationSettings('ic_stat_notification');
      const initSettings = InitializationSettings(android: androidInit);
      await _local.initialize(initSettings);

      const canal = AndroidNotificationChannel(
        'moove_asistencia',
        'Asistencia Moove',
        importance: Importance.high,
      );

      await _local
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(canal);

      await _onMessageSub?.cancel();
      _onMessageSub = FirebaseMessaging.onMessage.listen((
        RemoteMessage mensaje,
      ) {
        final notif = mensaje.notification;
        final titulo = notif?.title ?? mensaje.data['title']?.toString();
        final cuerpo = notif?.body ?? mensaje.data['body']?.toString();
        if (titulo != null || cuerpo != null) {
          mostrarLocal(titulo: titulo ?? '', cuerpo: cuerpo ?? '');
        }
      });

      await _onTokenRefreshSub?.cancel();
      _onTokenRefreshSub = _messaging.onTokenRefresh.listen((token) {
        debugPrint('FCM token actualizado');
      });
    } catch (e) {
      _initialized = false;
      debugPrint('Error inicializando NotificacionesService: $e');
    }
  }

  static Future<String?> obtenerToken() async {
    try {
      return await _messaging.getToken();
    } catch (e) {
      debugPrint('Error obteniendo token FCM: $e');
      return null;
    }
  }

  static Future<void> mostrarLocal({
    required String titulo,
    required String cuerpo,
  }) {
    const detalles = NotificationDetails(
      android: AndroidNotificationDetails(
        'moove_asistencia',
        'Asistencia Moove',
        importance: Importance.high,
        priority: Priority.high,
        icon: 'ic_stat_notification',
      ),
    );
    final id =
        ((DateTime.now().millisecondsSinceEpoch & 0xFFFFF) << 8) |
        (_notificationCounter++ & 0xFF);
    return _local.show(id, titulo, cuerpo, detalles);
  }

  static Future<void> dispose() async {
    await _onMessageSub?.cancel();
    _onMessageSub = null;
    await _onTokenRefreshSub?.cancel();
    _onTokenRefreshSub = null;
    _initialized = false;
  }
}
