import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class ScannerCarnetWidget extends StatefulWidget {
  final void Function(String cedula) onDetectado;
  final bool activo;

  const ScannerCarnetWidget({
    super.key,
    required this.onDetectado,
    this.activo = true,
  });

  @override
  State<ScannerCarnetWidget> createState() => _ScannerCarnetWidgetState();
}

class _ScannerCarnetWidgetState extends State<ScannerCarnetWidget>
    with WidgetsBindingObserver {
  static const MethodChannel _lifecycleChannel = MethodChannel(
    'com.uptp.moove/app_lifecycle',
  );
  static final RegExp _cedulaRegex = RegExp(r'^\d{6,10}$');
  static const Duration _globalCooldown = Duration(milliseconds: 1500);
  static const Duration _perCedulaCooldown = Duration(seconds: 15);

  MobileScannerController? _controller;
  bool? _hasCamera;
  DateTime? _ultimaDeteccionGlobal;
  final Map<String, DateTime> _ultimasDeteccionesPorCedula = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_verificarCamara());
  }

  Future<void> _verificarCamara() async {
    bool available = true;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final res = await _lifecycleChannel.invokeMethod<bool>('hasCamera');
        available = res ?? true;
      } on MissingPluginException {
        available = true;
      } on PlatformException {
        available = true;
      }
    }

    if (!mounted) return;
    if (available) {
      _controller = MobileScannerController(
        autoStart: widget.activo,
        detectionSpeed: DetectionSpeed.normal,
        formats: const [BarcodeFormat.qrCode, BarcodeFormat.code128],
      );
    }
    setState(() => _hasCamera = available);
  }

  @override
  void didUpdateWidget(covariant ScannerCarnetWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ctrl = _controller;
    if (ctrl == null) return;

    if (oldWidget.activo != widget.activo) {
      if (widget.activo) {
        if (!ctrl.value.isRunning) {
          unawaited(ctrl.start().catchError((_) {}));
        }
      } else {
        if (ctrl.value.isRunning) {
          unawaited(ctrl.stop().catchError((_) {}));
        }
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final ctrl = _controller;
    if (ctrl == null ||
        !ctrl.value.isInitialized ||
        !ctrl.value.hasCameraPermission) {
      return;
    }

    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        if (ctrl.value.isRunning) {
          unawaited(ctrl.stop().catchError((_) {}));
        }
      case AppLifecycleState.inactive:
        break;
      case AppLifecycleState.resumed:
        if (widget.activo && !ctrl.value.isRunning) {
          unawaited(ctrl.start().catchError((_) {}));
        }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final ctrl = _controller;
    _controller = null;
    if (ctrl != null) {
      unawaited(ctrl.dispose());
    }
    super.dispose();
  }

  void _procesarDeteccion(BarcodeCapture captura) {
    if (!widget.activo) return;

    final ahora = DateTime.now();
    if (_ultimaDeteccionGlobal != null &&
        ahora.difference(_ultimaDeteccionGlobal!) < _globalCooldown) {
      return;
    }

    final raw = captura.barcodes.firstOrNull?.rawValue;
    if (raw == null || raw.trim().isEmpty) return;

    final cedula = raw.trim().replaceFirst(RegExp(r'^[VEve]-?\s*'), '');
    if (!_cedulaRegex.hasMatch(cedula)) return;

    final ultimoPorCedula = _ultimasDeteccionesPorCedula[cedula];
    if (ultimoPorCedula != null &&
        ahora.difference(ultimoPorCedula) < _perCedulaCooldown) {
      return;
    }

    _ultimasDeteccionesPorCedula.removeWhere(
      (_, dt) => ahora.difference(dt) >= _perCedulaCooldown,
    );
    _ultimaDeteccionGlobal = ahora;
    _ultimasDeteccionesPorCedula[cedula] = ahora;
    widget.onDetectado(cedula);
  }

  @override
  Widget build(BuildContext context) {
    if (_hasCamera == null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          color: const Color(0xFF1A1A1A),
          child: const Center(
            child: CircularProgressIndicator(color: Color(0xFFB71C1C)),
          ),
        ),
      );
    }

    if (_hasCamera == false || _controller == null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          color: const Color(0xFF1A1A1A),
          padding: const EdgeInsets.all(16),
          child: const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.videocam_off_outlined,
                  color: Colors.white70,
                  size: 36,
                ),
                SizedBox(height: 8),
                Text(
                  'No hay cámara disponible en este dispositivo.\nUsa el ingreso manual de cédula.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final ctrl = _controller!;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: MobileScanner(
        controller: ctrl,
        onDetect: _procesarDeteccion,
        errorBuilder: (context, error, child) {
          final isPermission =
              error.errorCode == MobileScannerErrorCode.permissionDenied;
          return Container(
            color: const Color(0xFF1A1A1A),
            padding: const EdgeInsets.all(16),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isPermission
                        ? Icons.no_photography_outlined
                        : Icons.videocam_off_outlined,
                    color: Colors.white70,
                    size: 36,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isPermission
                        ? 'Permiso de cámara denegado.\nHabilítalo para escanear carnets.'
                        : 'No se pudo iniciar la cámara.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 10),
                  TextButton.icon(
                    onPressed: () {
                      unawaited(ctrl.start().catchError((_) {}));
                    },
                    icon: const Icon(Icons.refresh, color: Colors.white),
                    label: const Text(
                      'Reintentar',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}