import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'modules/auth/login.dart';
import 'modules/splash/splash_screen.dart';
import 'services/api_service.dart';
import 'widgets/app_bar.dart';
import 'services/notificaciones_service.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'services/sync_service.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<ScaffoldMessengerState> rootScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

void main() async {
  WidgetsBinding widgetsBinding = WidgetsFlutterBinding.ensureInitialized();
  FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    if (!kIsWeb) {
      await NotificacionesService.inicializar();
    }
  } catch (e) {
    debugPrint('Error durante la inicialización de Firebase: $e');
  }

  if (!kIsWeb) {
    try {
      await SyncService.instance.initialize();
    } catch (e) {
      debugPrint('Error inicializando SyncService: $e');
    }
  }

  final themeProvider = AppThemeProvider();
  await themeProvider.loadPrefs();

  runApp(BusApp(themeProvider: themeProvider));
}

class BusApp extends StatefulWidget {
  final AppThemeProvider themeProvider;
  const BusApp({super.key, required this.themeProvider});

  @override
  State<BusApp> createState() => _BusAppState();
}

class _BusAppState extends State<BusApp> with WidgetsBindingObserver {
  StreamSubscription<String>? _sessionExpiredSub;

  void _onThemeChanged() {
    if (mounted) setState(() {});
  }

  void _handleSessionExpired(String message) {
    rootNavigatorKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => LoginScreen(
          themeProvider: widget.themeProvider,
          sessionMessage: message,
        ),
      ),
      (route) => false,
    );
    rootScaffoldMessengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.themeProvider.addListener(_onThemeChanged);
    _sessionExpiredSub = ApiService.onSessionExpired.listen(
      _handleSessionExpired,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && ApiService.hasActiveToken) {
      unawaited(ApiService.validateSession(notifyOnExpiry: true));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.themeProvider.removeListener(_onThemeChanged);
    _sessionExpiredSub?.cancel();
    unawaited(ApiService.stopSessionWatcher());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      scaffoldMessengerKey: rootScaffoldMessengerKey,
      debugShowCheckedModeBanner: false,
      title: 'Moove',
      themeMode: widget.themeProvider.themeMode,
      theme: ThemeData(
        brightness: Brightness.light,
        fontFamily: 'Roboto',
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFB71C1C),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        fontFamily: 'Roboto',
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFB71C1C),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF121212),
        useMaterial3: true,
      ),
      home: MooveSplashScreen(themeProvider: widget.themeProvider),
    );
  }
}