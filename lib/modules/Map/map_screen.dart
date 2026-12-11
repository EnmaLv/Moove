import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:moove/services/sync_service.dart';

import '../../services/api_service.dart';
import '../../widgets/app_bar.dart';
import '../../widgets/bus_info_card.dart';
import '../../widgets/start_route_button.dart';
import '../../widgets/top_overlay.dart';
import '../Bus/bus_asistencia_screen.dart';
import '../Bus/bus_catalogo_screen.dart';
import '../Bus/bus_viaje_screen.dart';
import '../auth/login.dart';
import 'controllers/proximity_attendance_controller.dart';
import 'controllers/route_session_controller.dart';
import 'models/bus_model.dart';
import 'models/parada_mapa.dart';
import 'services/asistencia_service.dart';
import 'services/heading_helper.dart';
import 'services/osrm_streets.dart';
import 'services/tracking_service.dart';
import 'widgets/bus_marker_icon.dart';
import 'widgets/cancel_trip_dialog.dart';
import 'widgets/mi_bus_marker_layer.dart';

class MoviMap extends StatefulWidget {
  final Map<String, dynamic> usuario;
  final List<dynamic> roles;
  final AppThemeProvider themeProvider;

  const MoviMap({
    super.key,
    required this.usuario,
    required this.roles,
    required this.themeProvider,
  });

  @override
  State<MoviMap> createState() => _MoviMapState();
}

class _MoviMapState extends State<MoviMap> with WidgetsBindingObserver {
  static const _red = Color(0xFFB71C1C);
  static const double _velocidadMinimaParaRotar = 0.6;
  static const Duration _timeoutSenal = Duration(seconds: 20);
  static const MethodChannel _appLifecycleChannel = MethodChannel(
    'com.uptp.moove/app_lifecycle',
  );

  int _currentIndex = 0;
  bool _dialogoFinalizarAbierto = false;
  bool _mapaListo = false;
  bool _mapReady = false;

  final MapController _mapController = MapController();
  final TrackingService _trackingService = TrackingService();
  final RouteSessionController _routeController = RouteSessionController();
  late final ProximityAttendanceController _attendanceController;

  StreamSubscription<String>? _sessionExpiredSubscription;
  StreamSubscription<QuerySnapshot>? _firestoreSubscription;
  Map<String, BusEnMapa> _busesActivosFirebase = {};
  List<ParadaMapa> _todasParadas = [];

  LatLng? _miUbicacion;
  LatLng _centroInicial = const LatLng(9.546987, -69.192543);
  Timer? _watchdogSenal;

  final ValueNotifier<MiBusEstado> _miBusNotifier = ValueNotifier(
    const MiBusEstado(),
  );
  final ValueNotifier<List<Marker>> _markersNotifier = ValueNotifier(const []);
  final ValueNotifier<List<Polyline>> _polylinesNotifier = ValueNotifier(
    const [],
  );
  final ValueNotifier<LatLng?> _miUbicacionNotifier = ValueNotifier(null);
  final ValueNotifier<int> _busesActivosCountNotifier = ValueNotifier(0);
  final ValueNotifier<bool> _cargandoRutaNotifier = ValueNotifier(false);
  final ValueNotifier<bool> _trackingActivoNotifier = ValueNotifier(false);
  final ValueNotifier<bool> _seguirBusNotifier = ValueNotifier(true);
  final ValueNotifier<BusEnMapa?> _busSeleccionadoNotifier = ValueNotifier(
    null,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _routeController.addListener(_onRouteControllerChanged);
    _attendanceController = ProximityAttendanceController(
      getBusesActivos: () => _busesActivosFirebase,
      getViajeIdActivo: () => _routeController.viajeIdActivo,
      isScreenCurrent: () =>
          mounted && (ModalRoute.of(context)?.isCurrent ?? false),
      onUserLocationUpdated: (pos) {
        if (mounted) _miUbicacionNotifier.value = pos;
      },
      onSelectMultipleBuses: _mostrarSelectorBusCercano,
    );

    _sessionExpiredSubscription = ApiService.onSessionExpired.listen((_) {
      _watchdogSenal?.cancel();
      _firestoreSubscription?.cancel();
      _attendanceController.pausar();
      _routeController.reset();
      _miBusNotifier.value = const MiBusEstado();
      _trackingService.detenerSoloLocal();
    });

    _inicializarPantalla();
    _escucharBusesEnTiempoRealFirestore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sessionExpiredSubscription?.cancel();
    _firestoreSubscription?.cancel();
    _watchdogSenal?.cancel();
    _trackingService.detenerTracking(_routeController.viajeIdActivo);
    _routeController.removeListener(_onRouteControllerChanged);
    _routeController.dispose();
    _attendanceController.dispose();
    _miBusNotifier.dispose();
    _markersNotifier.dispose();
    _polylinesNotifier.dispose();
    _miUbicacionNotifier.dispose();
    _busesActivosCountNotifier.dispose();
    _cargandoRutaNotifier.dispose();
    _trackingActivoNotifier.dispose();
    _seguirBusNotifier.dispose();
    _busSeleccionadoNotifier.dispose();
    _mapController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      final viajeId = _routeController.viajeIdActivo;
      if (_routeController.trackingActivo && viajeId != null) {
        _routeController.reset();
        _trackingService.detenerSoloLocal();
      }
    }
  }

  void _onRouteControllerChanged() {
    if (!mounted) return;
    _trackingActivoNotifier.value = _routeController.trackingActivo;
    _polylinesNotifier.value = _routeController.construirPolylines(_red);
    _actualizarConteoBuses();
  }

  void _escucharBusesEnTiempoRealFirestore() {
    _firestoreSubscription = FirebaseFirestore.instance
        .collection('buses_activos')
        .snapshots()
        .listen(
          (snapshot) {
            if (!mounted) return;

            final Map<String, BusEnMapa> busesCargados = {};
            final ahora = DateTime.now();

            for (final doc in snapshot.docs) {
              try {
                final data = doc.data();
                final Timestamp? ultimaAct =
                    data['ultima_actualizacion'] as Timestamp?;
                if (ultimaAct == null) continue;
                if (ahora.difference(ultimaAct.toDate()).inMinutes > 3) {
                  continue;
                }
                final bus = BusEnMapa.tryFromFirestore(doc.id, data);
                if (bus != null) {
                  busesCargados[doc.id] = bus;
                }
              } catch (e) {
                debugPrint('Documento bus inválido (${doc.id}): $e');
              }
            }

            _busesActivosFirebase = busesCargados;
            final seleccionado = _busSeleccionadoNotifier.value;
            if (seleccionado != null) {
              _busSeleccionadoNotifier.value = busesCargados[seleccionado.id];
            }
            _actualizarConteoBuses();
            _actualizarMarcadoresMapa();
            unawaited(_attendanceController.reEvaluarConUltimaPosicion());
          },
          onError: (Object error) {
            debugPrint('Error en listener Firestore buses_activos: $error');
          },
        );
  }

  Future<void> _inicializarPantalla() async {
    Position? ultimaPosicion;
    try {
      final last = await Geolocator.getLastKnownPosition();
      if (last != null && !last.isMocked && mounted) {
        ultimaPosicion = last;
        final pos = LatLng(last.latitude, last.longitude);
        _centroInicial = pos;
        _miUbicacion = pos;
        _miUbicacionNotifier.value = pos;
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _mapaListo = true;
    });

    _attendanceController.iniciar();
    if (ultimaPosicion != null) {
      unawaited(_attendanceController.actualizarPosicion(ultimaPosicion));
    }
    await Future.wait([
      _obtenerUbicacionInicialUsuario(),
      _cargarTodasLasParadas(),
    ]);
    if (mounted) {
      await _verificarYRestaurarViajeActivo();
    }
  }

  Future<void> _cargarTodasLasParadas() async {
    try {
      final response = await ApiService.get('/paradas');
      final data = response['data'] as List<dynamic>? ?? [];
      if (!mounted) return;

      final parsed = <ParadaMapa>[];
      for (final item in data) {
        final p = ParadaMapa.tryParse(item);
        if (p != null) parsed.add(p);
      }
      _todasParadas = parsed;
      _actualizarMarcadoresMapa();
    } catch (e) {
      debugPrint('Error cargando paradas: $e');
    }
  }

  Future<void> _verificarYRestaurarViajeActivo() async {
    try {
      final responseActive = await ApiService.get('/mi-viaje-activo');
      if (responseActive['data'] != null &&
          responseActive['data'] is Map<String, dynamic>) {
        final viajeData = responseActive['data'] as Map<String, dynamic>;
        final String estadoActual = viajeData['estado']?.toString() ?? '';

        if (estadoActual == 'en_curso') {
          debugPrint("Viaje 'en_curso' detectado. Restaurando ruta...");
          await _procesarEIniciarRuta(viajeData, esRestauracion: true);
        }
      }
    } catch (e) {
      debugPrint('Error al verificar viaje activo: $e');
    }
  }

  Future<BusCercano?> _mostrarSelectorBusCercano(
    List<BusCercano> candidatos,
  ) {
    return showDialog<BusCercano>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('¿A cuál bus subiste?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: candidatos
              .map(
                (c) => ListTile(
                  title: Text(c.bus.placa),
                  subtitle: Text('${c.distanciaMetros.toStringAsFixed(0)} m'),
                  onTap: () => Navigator.pop(ctx, c),
                ),
              )
              .toList(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Ninguno'),
          ),
        ],
      ),
    );
  }

  Future<Position?> _obtenerPositionGPSCompleta() async {
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 12),
        ),
      );
      if (!position.isMocked) {
        return position;
      }
    } catch (_) {}

    try {
      final lastPosition = await Geolocator.getLastKnownPosition();
      if (lastPosition != null && !lastPosition.isMocked) {
        return lastPosition;
      }
    } catch (_) {}

    return null;
  }

  Future<LatLng?> _obtenerPosicionGPS() async {
    final pos = await _obtenerPositionGPSCompleta();
    if (pos != null) {
      return LatLng(pos.latitude, pos.longitude);
    }
    return _miUbicacion;
  }

  void _moverMapaSeguro(LatLng destino, double zoom) {
    if (!mounted || !_mapaListo || !_mapReady) return;
    _mapController.move(destino, zoom);
  }

  void _ajustarCamaraARuta(List<LatLng> puntos) {
    if (!mounted || !_mapReady || puntos.isEmpty) return;
    final bounds = LatLngBounds.fromPoints(puntos);
    if (bounds.northEast != bounds.southWest) {
      _mapController.fitCamera(
        CameraFit.bounds(bounds: bounds, padding: const EdgeInsets.all(60.0)),
      );
    } else {
      _moverMapaSeguro(puntos.first, 16.0);
    }
  }

  Future<void> _obtenerUbicacionInicialUsuario() async {
    try {
      final ok = await _trackingService.solicitarPermisos();
      if (!ok || !mounted) return;

      // Reinicia el stream tras confirmar permisos por si se concedieron recién.
      if (!_routeController.trackingActivo) {
        _attendanceController.iniciar();
      }

      final position = await _obtenerPositionGPSCompleta();
      if (position != null && mounted) {
        final posLatLng = LatLng(position.latitude, position.longitude);
        _miUbicacion = posLatLng;
        _centroInicial = posLatLng;
        if (!_routeController.trackingActivo) {
          _miUbicacionNotifier.value = posLatLng;
          _moverMapaSeguro(posLatLng, 15.0);
          unawaited(_attendanceController.actualizarPosicion(position));
        }
      }
    } catch (e) {
      debugPrint('No se pudo obtener la ubicación GPS inicial: $e');
    }
  }

  void _mostrarInfoParada(int numero, String nombre) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Text(
                  '$numero',
                  style: TextStyle(
                    color: Colors.blue.shade900,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Parada $numero: $nombre',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: Colors.blue.shade900,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  void _mostrarInfoParadaGenerica(String nombre) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          nombre,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.blue.shade900,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  void _actualizarConteoBuses() {
    _busesActivosCountNotifier.value =
        _busesActivosFirebase.length +
        (_routeController.trackingActivo ? 1 : 0);
  }

  void _actualizarMarcadoresMapa() {
    if (!mounted) return;
    final nuevosMarkers = <Marker>[];
    final puntosEnRuta = <LatLng>{};
    final paradasRuta = _routeController.paradasRuta;

    for (int i = 0; i < paradasRuta.length; i++) {
      final parada = paradasRuta[i];
      puntosEnRuta.add(parada.punto);

      nuevosMarkers.add(
        Marker(
          key: ValueKey('ruta_parada_$i'),
          point: parada.punto,
          width: 32,
          height: 32,
          child: GestureDetector(
            onTap: () => _mostrarInfoParada(i + 1, parada.nombre),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.blue.shade900,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2.5),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Center(
                child: Text(
                  '${i + 1}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    for (int i = 0; i < _todasParadas.length; i++) {
      final parada = _todasParadas[i];
      if (puntosEnRuta.contains(parada.punto)) continue;

      nuevosMarkers.add(
        Marker(
          key: ValueKey('parada_$i'),
          point: parada.punto,
          width: 26,
          height: 26,
          child: GestureDetector(
            onTap: () => _mostrarInfoParadaGenerica(parada.nombre),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.blue.shade700,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
              child: const Icon(
                Icons.directions_bus,
                color: Colors.white,
                size: 12,
              ),
            ),
          ),
        ),
      );
    }

    _busesActivosFirebase.forEach((id, bus) {
      if (id == _routeController.viajeIdActivo) return;

      nuevosMarkers.add(
        Marker(
          key: ValueKey('bus_$id'),
          point: bus.posicion,
          width: 70,
          height: 60,
          child: GestureDetector(
            onTap: () => _busSeleccionadoNotifier.value = bus,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade800,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    bus.placa,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 8,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                BusMarkerIcon(
                  heading: bus.heading,
                  size: 32,
                  activo: bus.enMovimiento,
                ),
              ],
            ),
          ),
        ),
      );
    });

    _markersNotifier.value = nuevosMarkers;
  }

  void _actualizarMiBusEstado({
    LatLng? posicion,
    double? rumbo,
    bool? activo,
    bool? senalPerdida,
    String? placa,
  }) {
    _miBusNotifier.value = _miBusNotifier.value.copyWith(
      posicion: posicion,
      rumbo: rumbo,
      activo: activo,
      senalPerdida: senalPerdida,
      placa: placa,
    );
  }

  void _iniciarWatchdogSenal() {
    _watchdogSenal?.cancel();
    _watchdogSenal = Timer.periodic(const Duration(seconds: 5), (_) {
      final ultima = _trackingService.ultimaActualizacion;
      if (ultima == null) return;
      final sinSenal = DateTime.now().difference(ultima) > _timeoutSenal;
      if (sinSenal != _miBusNotifier.value.senalPerdida) {
        _actualizarMiBusEstado(senalPerdida: sinSenal);
      }
    });
  }

  Future<void> _iniciarRuta() async {
    final ok = await _trackingService.solicitarPermisos();
    if (!mounted) return;

    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Permisos de ubicación requeridos')),
      );
      return;
    }

    _cargandoRutaNotifier.value = true;

    try {
      final origen = await _obtenerPosicionGPS();
      if (!mounted) return;
      if (origen == null) {
        _cargandoRutaNotifier.value = false;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo determinar tu posición GPS actual.'),
          ),
        );
        return;
      }

      final responseActive = await ApiService.get('/mi-viaje-activo');
      if (!mounted) return;

      Map<String, dynamic>? viajeData;
      if (responseActive['data'] != null &&
          responseActive['data'] is Map<String, dynamic>) {
        viajeData = responseActive['data'] as Map<String, dynamic>;
      }

      if (viajeData == null) {
        _cargandoRutaNotifier.value = false;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              responseActive['message']?.toString() ??
                  'No tienes ningún viaje asignado o programado.',
            ),
          ),
        );
        return;
      }

      await _procesarEIniciarRuta(
        viajeData,
        esRestauracion: false,
        origenPrevia: origen,
      );
    } catch (e) {
      debugPrint('Error al iniciar viaje: $e');
      if (mounted) {
        _cargandoRutaNotifier.value = false;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No se pudo iniciar el viaje. Verifica tu conexión e intenta nuevamente.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _procesarEIniciarRuta(
    Map<String, dynamic> viajeData, {
    required bool esRestauracion,
    LatLng? origenPrevia,
  }) async {
    final String viajeId = viajeData['id'].toString();
    final String placa = viajeData['vehiculo']?['placa']?.toString() ?? 'S/N';
    final String rutaNombre =
        viajeData['bus_ruta']?['nombre']?.toString() ?? 'Sin Ruta';
    final String sede = viajeData['vehiculo']?['sede']?.toString() ?? 'UPTP';
    final String estadoActual =
        viajeData['estado']?.toString() ?? 'programado';

    final List<dynamic> paradasRaw =
        viajeData['bus_ruta']?['paradas'] as List<dynamic>? ?? [];
    final List<ParadaMapa> paradasCargadas = [];
    final dynamic kmInicioRaw =
        viajeData['km_inicio'] ?? viajeData['vehiculo']?['km_actual'] ?? 0;
    final num kmInicio = num.tryParse(kmInicioRaw.toString()) ?? 0;

    for (int i = 0; i < paradasRaw.length; i++) {
      final p = ParadaMapa.tryParse(
        paradasRaw[i],
        fallbackNombre: 'Parada ${i + 1}',
      );
      if (p != null) paradasCargadas.add(p);
    }

    final origen = origenPrevia ?? await _obtenerPosicionGPS();
    if (!mounted) return;

    if (origen == null) {
      _cargandoRutaNotifier.value = false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo determinar tu posición GPS actual.'),
        ),
      );
      return;
    }

    if (estadoActual == 'programado' && !esRestauracion) {
      final startRes = await ApiService.post('/viajes/$viajeId/iniciar', {});
      if (!mounted) return;
      if (startRes['success'] != true) {
        _cargandoRutaNotifier.value = false;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              startRes['message']?.toString() ??
                  'No se pudo iniciar el viaje en el servidor.',
            ),
            backgroundColor: _red,
          ),
        );
        return;
      }
    }

    final int paradaInicial = esRestauracion
        ? _routeController.estimarParadaObjetivoInicial(origen, paradasCargadas)
        : 0;

    final secuenciaRuta = _routeController.construirSecuenciaRuta(
      origen,
      paradasCargadas,
      paradaInicial,
    );

    final puntos = await obtenerRutaCalles(secuenciaRuta);
    if (!mounted) return;

    _miUbicacion = origen;
    _cargandoRutaNotifier.value = false;
    _miUbicacionNotifier.value = null;
    _seguirBusNotifier.value = true;

    _attendanceController.pausar();

    _routeController.iniciarSesion(
      viajeId: viajeId,
      kmInicio: kmInicio,
      paradas: paradasCargadas,
      rutaCalles: puntos,
      paradaInicial: paradaInicial,
    );

    _actualizarMiBusEstado(
      posicion: origen,
      activo: true,
      senalPerdida: false,
      placa: placa,
    );
    _iniciarWatchdogSenal();
    _actualizarMarcadoresMapa();
    _ajustarCamaraARuta(puntos);

    _trackingService.iniciarTracking(
      viajeId: viajeId,
      placa: placa,
      rutaNombre: rutaNombre,
      sede: sede,
      posicionInicial: origen,
      onCanceladoExternamente: () {
        if (!mounted || !_routeController.trackingActivo) return;
        _cancelarRuta(eliminarFirestore: false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'El viaje fue finalizado o cancelado desde la central.',
            ),
            backgroundColor: _red,
          ),
        );
      },
      onPositionChanged: _onDriverPositionChanged,
    );

    if (esRestauracion && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ruta restaurada automáticamente.'),
          backgroundColor: Colors.blue,
        ),
      );
    }
  }

  void _onDriverPositionChanged(Position pos) {
    if (!mounted) return;
    final nuevaPos = LatLng(pos.latitude, pos.longitude);

    double? nuevoRumbo;
    if (pos.headingAccuracy >= 0 && pos.headingAccuracy <= 60) {
      nuevoRumbo = pos.heading;
    } else if (pos.speed >= _velocidadMinimaParaRotar && _miUbicacion != null) {
      nuevoRumbo = calcularBearing(_miUbicacion!, nuevaPos);
    }

    _miUbicacion = nuevaPos;
    final resultado = _routeController.actualizarPosicion(
      nuevaPos,
      accuracy: pos.accuracy,
    );

    _actualizarMiBusEstado(
      posicion: nuevaPos,
      rumbo: nuevoRumbo,
      senalPerdida: false,
    );

    if (_seguirBusNotifier.value) {
      _moverMapaSeguro(nuevaPos, _mapController.camera.zoom);
    }

    if (resultado.debeRecalcular) {
      unawaited(
        _routeController.recalcularSiDesviado(
          nuevaPos,
          distanciaMinima: resultado.distanciaMinima,
          accuracy: pos.accuracy,
        ),
      );
    }

    if (_routeController.rutaCompletada && !_dialogoFinalizarAbierto) {
      _finalizarRutaAutomatico();
    }
  }

  Future<void> _finalizarRutaAutomatico() async {
    final viajeId = _routeController.viajeIdActivo;
    if (viajeId == null || _dialogoFinalizarAbierto) return;

    _dialogoFinalizarAbierto = true;

    final distanciaKm = _routeController.calcularDistanciaTotalKm();
    final kmFin = _routeController.kmInicio + distanciaKm;

    try {
      await SyncService.instance.enqueue(
        type: 'finalizar_viaje',
        endpoint: '/viajes/$viajeId/finalizar',
        payload: {'km_fin': kmFin, 'litros_gastados': 0, 'hubo_desvio': false},
      );

      await _trackingService.detenerTracking(viajeId);
      _llegarAlDestino();

      await SyncService.instance.flush();
    } catch (e) {
      debugPrint('Error guardando finalización local: $e');
    } finally {
      _dialogoFinalizarAbierto = false;
    }
  }

  void _llegarAlDestino() {
    if (!mounted) return;
    _watchdogSenal?.cancel();
    _routeController.reset();
    _attendanceController.reanudar();
    _miBusNotifier.value = const MiBusEstado();
    _miUbicacionNotifier.value = _miUbicacion;
    _actualizarMarcadoresMapa();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Row(
          children: [
            Icon(Icons.check_circle, color: Colors.white),
            SizedBox(width: 10),
            Text('¡Ruta completada e informada al sistema!'),
          ],
        ),
        backgroundColor: const Color(0xFF2E7D32),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  void _cancelarRuta({bool eliminarFirestore = true}) {
    final viajeId = _routeController.viajeIdActivo;
    _watchdogSenal?.cancel();
    _routeController.reset();
    if (eliminarFirestore) {
      _trackingService.detenerTracking(viajeId);
    } else {
      _trackingService.detenerSoloLocal();
    }
    _attendanceController.reanudar();
    _miBusNotifier.value = const MiBusEstado();
    _miUbicacionNotifier.value = _miUbicacion;
    _actualizarMarcadoresMapa();
  }

  Future<void> _mostrarDialogoCancelar() async {
    final viajeId = _routeController.viajeIdActivo;
    if (viajeId == null) return;

    final cancelado = await CancelTripDialog.show(context, viajeId: viajeId);
    if (cancelado && mounted) {
      _cancelarRuta();
    }
  }

  Future<void> _cerrarSesionSegura() async {
    final viajeId = _routeController.viajeIdActivo;
    if (_routeController.trackingActivo && viajeId != null) {
      final confirmar = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Ruta en Curso'),
          content: const Text(
            'Tienes un viaje activo. Si cierras sesión, la transmisión GPS se detendrá. ¿Deseas salir?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: _red),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text(
                'Cerrar Sesión',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      );

      if (confirmar != true) return;
      _routeController.reset();
      _miBusNotifier.value = const MiBusEstado();
      await _trackingService.detenerTracking(viajeId);
    }

    await ApiService.logout();

    if (mounted) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => LoginScreen(themeProvider: widget.themeProvider),
        ),
      );
    }
  }

  bool get _esGestion => widget.roles.any((r) {
    final slug = (r['slug'] ?? '').toString().toLowerCase();
    return slug == 'jefe-transporte' || slug == 'administrador';
  });

  bool get _esOperativo => widget.roles.any((r) {
    final slug = (r['slug'] ?? '').toString().toLowerCase();
    return slug == 'conductor' ||
        slug == 'jefe-transporte' ||
        slug == 'administrador';
  });

  bool get _puedeIniciarRuta => _esOperativo;

  String? get _rolNombre =>
      widget.roles.isEmpty ? null : widget.roles.first['nombre'] as String?;

  List<NavItem> get _navItems {
    final items = [
      const NavItem(
        label: 'Mapa',
        icon: Icons.map_outlined,
        activeIcon: Icons.map,
      ),
    ];
    if (_esGestion) {
      items.add(
        const NavItem(
          label: 'Catalogo',
          icon: Icons.directions_bus_outlined,
          activeIcon: Icons.directions_bus,
        ),
      );
    }
    items.add(
      const NavItem(
        label: 'Viajes',
        icon: Icons.calendar_today_outlined,
        activeIcon: Icons.calendar_today,
      ),
    );
    if (_esOperativo) {
      items.add(
        const NavItem(
          label: 'Asistencia',
          icon: Icons.qr_code_scanner_outlined,
          activeIcon: Icons.qr_code_scanner,
        ),
      );
    }
    return items;
  }

  void _onNavTap(int index) {
    final item = _navItems[index];

    if (item.label == 'Mapa') {
      setState(() => _currentIndex = index);
      return;
    }

    if (item.label == 'Catalogo') {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              BusCatalogoScreen(themeProvider: widget.themeProvider),
        ),
      );
      return;
    }

    if (item.label == 'Viajes') {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => BusViajeScreen(themeProvider: widget.themeProvider),
        ),
      );
      return;
    }

    if (item.label == 'Asistencia') {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => BusAsistenciaScreen(
            themeProvider: widget.themeProvider,
            viajeIdActivo: _routeController.viajeIdActivo,
          ),
        ),
      );
      return;
    }
  }

  Widget _buildMapPage() {
    const String cartoApiKey = 'cb1_3i2u_1_3ff408209bcefd9385697d48';
    if (!_mapaListo) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: _red),
            SizedBox(height: 14),
            Text(
              'Inicializando sistema de mapas...',
              style: TextStyle(color: Colors.grey, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    const darkUrl =
        'https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png?key=$cartoApiKey';

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: _centroInicial,
            initialZoom: 15.0,
            minZoom: 4.0,
            maxZoom: 18.0,
            onMapReady: () {
              _mapReady = true;
              if (_routeController.trackingActivo &&
                  _routeController.rutaCalles.isNotEmpty) {
                _ajustarCamaraARuta(_routeController.rutaCalles);
              } else if (_miUbicacion != null) {
                _moverMapaSeguro(_miUbicacion!, 15.0);
              }
            },
            onPositionChanged: (camera, hasGesture) {
              if (hasGesture && _seguirBusNotifier.value) {
                _seguirBusNotifier.value = false;
              }
            },
            cameraConstraint: CameraConstraint.contain(
              bounds: LatLngBounds(
                const LatLng(-89.9, -180.0),
                const LatLng(89.9, 180.0),
              ),
            ),
          ),
          children: [
            TileLayer(
              urlTemplate: isDark
                  ? darkUrl
                  : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              subdomains: isDark ? const ['a', 'b', 'c', 'd'] : const [],
              userAgentPackageName: 'com.uptp.moove',
              panBuffer: 0,
              keepBuffer: 1,
              evictErrorTileStrategy: EvictErrorTileStrategy.dispose,
            ),
            ValueListenableBuilder<List<Polyline>>(
              valueListenable: _polylinesNotifier,
              builder: (context, polylines, _) {
                if (polylines.isEmpty) return const SizedBox.shrink();
                return PolylineLayer(polylines: polylines);
              },
            ),
            ValueListenableBuilder<List<Marker>>(
              valueListenable: _markersNotifier,
              builder: (context, markers, _) {
                return MarkerLayer(markers: markers);
              },
            ),
            MiBusMarkerLayer(
              notifier: _miBusNotifier,
              colorActivo: Colors.green.shade800,
              colorInactivo: _red,
            ),
            ValueListenableBuilder<LatLng?>(
              valueListenable: _miUbicacionNotifier,
              builder: (context, miUbicacionActual, _) {
                if (miUbicacionActual == null) return const SizedBox.shrink();
                return MarkerLayer(
                  markers: [
                    Marker(
                      point: miUbicacionActual,
                      width: 22,
                      height: 22,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.blue.shade600,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.blue.withValues(alpha: 0.4),
                              blurRadius: 8,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
        ValueListenableBuilder<bool>(
          valueListenable: _cargandoRutaNotifier,
          builder: (context, cargandoRuta, _) {
            if (cargandoRuta) {
              return Container(
                color: Colors.black.withValues(alpha: 0.3),
                child: const Center(
                  child: Card(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text('Conectando viaje y calculando ruta...'),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }
            return ValueListenableBuilder<bool>(
              valueListenable: _trackingActivoNotifier,
              builder: (context, trackingActivo, _) {
                return Stack(
                  children: [
                    if (trackingActivo)
                      Positioned(
                        right: 16,
                        bottom: 80,
                        child: ValueListenableBuilder<bool>(
                          valueListenable: _seguirBusNotifier,
                          builder: (context, seguirBus, _) {
                            if (seguirBus) return const SizedBox.shrink();
                            return FloatingActionButton.small(
                              heroTag: 'recenter_bus',
                              backgroundColor: Colors.white,
                              foregroundColor: _red,
                              onPressed: () {
                                _seguirBusNotifier.value = true;
                                if (_miUbicacion != null) {
                                  _moverMapaSeguro(
                                    _miUbicacion!,
                                    _mapController.camera.zoom,
                                  );
                                }
                              },
                              child: const Icon(Icons.my_location),
                            );
                          },
                        ),
                      ),
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 16,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ValueListenableBuilder<BusEnMapa?>(
                            valueListenable: _busSeleccionadoNotifier,
                            builder: (context, busSeleccionado, _) {
                              if (busSeleccionado == null) {
                                return const SizedBox.shrink();
                              }
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: BusInfoCard(
                                  bus: busSeleccionado,
                                  onClose: () =>
                                      _busSeleccionadoNotifier.value = null,
                                ),
                              );
                            },
                          ),
                          if (trackingActivo)
                            CancelarRutaButton(onTap: _mostrarDialogoCancelar)
                          else if (_puedeIniciarRuta)
                            IniciarRutaPanel(onReal: _iniciarRuta),
                        ],
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: _trackingActivoNotifier,
      builder: (context, trackingActivo, child) {
        return PopScope(
          canPop: !trackingActivo,
          onPopInvokedWithResult: (didPop, _) async {
            if (!didPop && _routeController.trackingActivo) {
              try {
                await _appLifecycleChannel.invokeMethod<void>(
                  'moveToBackground',
                );
              } on PlatformException catch (e) {
                debugPrint('moveToBackground falló: $e');
              } on MissingPluginException {
                // Ignorar en plataformas sin canal nativo.
              }
            }
          },
          child: child!,
        );
      },
      child: Scaffold(
        extendBodyBehindAppBar: true,
        body: Stack(
          children: [
            _buildMapPage(),
            Positioned(
              top: MediaQuery.of(context).padding.top + 12,
              left: 16,
              right: 16,
              child: ValueListenableBuilder<int>(
                valueListenable: _busesActivosCountNotifier,
                builder: (context, busesActivos, _) {
                  return TopOverlay(
                    usuario: widget.usuario,
                    busesActivos: busesActivos,
                  );
                },
              ),
            ),
          ],
        ),
        bottomNavigationBar: AppBottomNav(
          items: _navItems,
          currentIndex: _currentIndex,
          onTap: _onNavTap,
          themeProvider: widget.themeProvider,
          userName: widget.usuario['nombre'] as String?,
          userRole: _rolNombre,
          onLogout: _cerrarSesionSegura,
        ),
      ),
    );
  }
}
