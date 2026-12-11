import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../widgets/app_bar.dart';
import 'model/asistencia_pasajero_model.dart';
import 'service/asistencia_pasajero_service.dart';
import 'widgets/scanner_carnet_widget.dart';

class BusAsistenciaScreen extends StatefulWidget {
  final String? viajeIdActivo;
  final AppThemeProvider themeProvider;

  const BusAsistenciaScreen({
    super.key,
    required this.viajeIdActivo,
    required this.themeProvider,
  });

  @override
  State<BusAsistenciaScreen> createState() => _BusAsistenciaScreenState();
}

class _BusAsistenciaScreenState extends State<BusAsistenciaScreen> {
  static const _red = Color(0xFFB71C1C);
  static final RegExp _cedulaRegex = RegExp(r'^\d{6,10}$');

  bool _procesando = false;
  String? _manualError;
  final List<ResultadoAsistencia> _historial = [];
  final TextEditingController _cedulaManualCtrl = TextEditingController();

  @override
  void dispose() {
    _cedulaManualCtrl.dispose();
    super.dispose();
  }

  Future<bool> _registrar(String cedula) async {
    if (_procesando || widget.viajeIdActivo == null) return false;
    setState(() => _procesando = true);

    try {
      final resultado = await AsistenciaPasajeroService.registrarPorCedula(
        viajeId: widget.viajeIdActivo!,
        cedula: cedula,
      );
      if (!mounted) return false;
      setState(() => _historial.insert(0, resultado));
      return resultado.exito || resultado.yaRegistrado;
    } catch (_) {
      if (!mounted) return false;
      setState(() => _historial.insert(
        0,
        const ResultadoAsistencia(
          exito: false,
          mensaje: 'Error de conexión al registrar.',
        ),
      ));
      return false;
    } finally {
      if (mounted) setState(() => _procesando = false);
    }
  }

  Future<void> _registrarManual() async {
    if (_procesando) return;
    final cedula = _cedulaManualCtrl.text.trim();
    if (!_cedulaRegex.hasMatch(cedula)) {
      setState(() => _manualError = 'Ingresa una cédula válida (6 a 10 dígitos).');
      return;
    }
    setState(() => _manualError = null);
    FocusScope.of(context).unfocus();

    final limpiar = await _registrar(cedula);
    if (mounted && limpiar) {
      _cedulaManualCtrl.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (widget.viajeIdActivo == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Asistencia'),
          backgroundColor: _red,
          foregroundColor: Colors.white,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'No tienes un viaje en curso. Inicia tu ruta desde el mapa para poder registrar asistencia.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: Colors.grey),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF5F5F5),
      appBar: AppBar(
        title: const Text('Asistencia'),
        backgroundColor: _red,
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 230),
              child: AspectRatio(
                aspectRatio: 1.3,
                child: ScannerCarnetWidget(
                  activo: !_procesando,
                  onDetectado: _registrar,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _cedulaManualCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 10,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (_) {
                      if (_manualError != null) {
                        setState(() => _manualError = null);
                      }
                    },
                    decoration: InputDecoration(
                      hintText: 'O ingresa la cédula manualmente',
                      counterText: '',
                      errorText: _manualError,
                      filled: true,
                      fillColor: isDark ? const Color(0xFF1F2937) : Colors.white,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onSubmitted: (_) => _registrarManual(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  style: IconButton.styleFrom(backgroundColor: _red),
                  onPressed: _procesando ? null : _registrarManual,
                  icon: const Icon(Icons.check, color: Colors.white),
                ),
              ],
            ),
          ),
          if (_procesando) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(color: _red),
          ],
          const SizedBox(height: 8),
          Expanded(
            child: _historial.isEmpty
                ? const Center(
                    child: Text('Aún no hay registros en este viaje.', style: TextStyle(color: Colors.grey)),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    itemCount: _historial.length,
                    itemBuilder: (_, i) {
                      final r = _historial[i];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1F2937) : Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border(
                            left: BorderSide(
                              color: r.exito
                                  ? Colors.green
                                  : (r.yaRegistrado ? Colors.orange : Colors.red),
                              width: 4,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              r.exito
                                  ? Icons.check_circle
                                  : (r.yaRegistrado ? Icons.info : Icons.error),
                              color: r.exito
                                  ? Colors.green
                                  : (r.yaRegistrado ? Colors.orange : Colors.red),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (r.nombre != null)
                                    Text(r.nombre!, style: const TextStyle(fontWeight: FontWeight.bold)),
                                  Text(r.mensaje, style: const TextStyle(fontSize: 12)),
                                ],
                              ),
                            ),
                            if (r.pasajerosTotal != null)
                              Text('#${r.pasajerosTotal}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}