import 'package:flutter/material.dart';
import '../model/bus_vehicle_model.dart';
import '../model/bus_model.dart';
import '../model/bus_fuel_type_model.dart';
import 'common/bus_form_sheet_shell.dart';

class VehicleFormSheet extends StatefulWidget {
  final BusVehiculo? vehiculo;
  final List<BusModelo> modelos;
  final List<BusTipoCombustible> combustibles;
  final List<Map<String, dynamic>> sedes;

  const VehicleFormSheet({
    super.key,
    this.vehiculo,
    required this.modelos,
    required this.combustibles,
    required this.sedes,
  });

  @override
  State<VehicleFormSheet> createState() => _VehicleFormSheetState();
}

class _VehicleFormSheetState extends State<VehicleFormSheet> {
  static const _red = Color(0xFFB71C1C);
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _placaCtrl;
  late TextEditingController _anioCtrl;
  late TextEditingController _colorCtrl;
  late TextEditingController _pesoCtrl;
  late TextEditingController _pasajerosCtrl;
  late TextEditingController _bocasCtrl;
  late TextEditingController _tanqueCtrl;
  late TextEditingController _consumoCtrl;
  late TextEditingController _kmCtrl;
  late TextEditingController _kmMaintCtrl;

  BusModelo? _modeloSel;
  BusTipoCombustible? _combustibleSel;
  int? _sedeSelId;
  String? _estadoSel;
  bool _submitted = false;

  bool get _esEditar => widget.vehiculo != null;

  static const Set<String> _validEstados = {
    'disponible',
    'en_ruta',
    'mantenimiento',
  };

  @override
  void initState() {
    super.initState();
    final v = widget.vehiculo;

    _placaCtrl = TextEditingController(text: v?.placa ?? '');
    _anioCtrl = TextEditingController(text: v?.anio.toString() ?? '');
    _colorCtrl = TextEditingController(text: v?.color ?? '');
    _pesoCtrl = TextEditingController(text: v?.peso.toString() ?? '');
    _pasajerosCtrl = TextEditingController(
      text: v?.cantidadPasajeros.toString() ?? '',
    );
    _bocasCtrl = TextEditingController(
      text: v?.cantidadBocas.toString() ?? '1',
    );
    _tanqueCtrl = TextEditingController(
      text: v?.capacidadTanqueLitros.toString() ?? '',
    );
    _consumoCtrl = TextEditingController(
      text: v?.consumoLitrosKm.toString() ?? '',
    );
    _kmCtrl = TextEditingController(text: v?.kmActual.toString() ?? '0');
    _kmMaintCtrl = TextEditingController(
      text: v?.kmProximoMantenimiento.toString() ?? '',
    );

    if (_esEditar) {
      _modeloSel = widget.modelos.where((m) => m.id == v!.modeloId).firstOrNull;
      _combustibleSel = widget.combustibles
          .where((c) => c.id == v!.tipoCombustibleId)
          .firstOrNull;
      final sedeIds = widget.sedes.map((s) => _parseId(s['id'])).whereType<int>();
      _sedeSelId = sedeIds.contains(v!.sedeId) ? v.sedeId : null;
      _estadoSel = _validEstados.contains(v.estado) ? v.estado : null;
    } else {
      _estadoSel = 'disponible';
      if (widget.sedes.isNotEmpty) {
        _sedeSelId = _parseId(widget.sedes.first['id']);
      }
    }
  }

  static int? _parseId(dynamic raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '');
  }

  static int? _tryInt(String? val) => int.tryParse(val?.trim() ?? '');

  static double? _tryDouble(String? val) =>
      double.tryParse((val?.trim() ?? '').replaceAll(',', '.'));

  String? _validateRequired(String? val) =>
      (val == null || val.trim().isEmpty) ? 'Requerido' : null;

  String? _validatePositiveInt(String? val, {int min = 1, int? max}) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) return 'Requerido';
    final parsed = int.tryParse(trimmed);
    if (parsed == null) return 'Número inválido';
    if (parsed < min) return 'Mínimo $min';
    if (max != null && parsed > max) return 'Máximo $max';
    return null;
  }

  String? _validateDouble(String? val, {double min = 0, bool strictlyPositive = false}) {
    final trimmed = val?.trim() ?? '';
    if (trimmed.isEmpty) return 'Requerido';
    final parsed = _tryDouble(trimmed);
    if (parsed == null) return 'Número inválido';
    if (strictlyPositive ? parsed <= min : parsed < min) {
      return strictlyPositive ? 'Debe ser > $min' : 'Mínimo $min';
    }
    return null;
  }

  @override
  void dispose() {
    _placaCtrl.dispose();
    _anioCtrl.dispose();
    _colorCtrl.dispose();
    _pesoCtrl.dispose();
    _pasajerosCtrl.dispose();
    _bocasCtrl.dispose();
    _tanqueCtrl.dispose();
    _consumoCtrl.dispose();
    _kmCtrl.dispose();
    _kmMaintCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_submitted) return;
    if (!_formKey.currentState!.validate() ||
        _modeloSel == null ||
        _combustibleSel == null ||
        _sedeSelId == null ||
        _estadoSel == null) {
      return;
    }

    final anio = _tryInt(_anioCtrl.text);
    final peso = _tryInt(_pesoCtrl.text);
    final pasajeros = _tryInt(_pasajerosCtrl.text);
    final bocas = _tryInt(_bocasCtrl.text);
    final tanque = _tryDouble(_tanqueCtrl.text);
    final consumo = _tryDouble(_consumoCtrl.text);
    final km = _tryDouble(_kmCtrl.text);
    final kmMaint = _tryDouble(_kmMaintCtrl.text);

    if (anio == null ||
        peso == null ||
        pasajeros == null ||
        bocas == null ||
        tanque == null ||
        consumo == null ||
        km == null ||
        kmMaint == null) {
      return;
    }

    _submitted = true;
    Navigator.pop(context, {
      'placa': _placaCtrl.text.trim().toUpperCase(),
      'modelo_id': _modeloSel!.id,
      'anio': anio,
      'color': _colorCtrl.text.trim(),
      'peso': peso,
      'cantidad_pasajeros': pasajeros,
      'tipo_combustible_id': _combustibleSel!.id,
      'cantidad_cilindros': bocas,
      'capacidad_tanque_litros': tanque,
      'consumo_litros_km': consumo,
      'km_actual': km,
      'km_proximo_mantenimiento': kmMaint,
      'sede_id': _sedeSelId,
      'estado': _estadoSel,
    });
  }

  InputDecoration _deco(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, size: 20),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _red, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BusFormSheetShell(
      formKey: _formKey,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      submitLabel: _esEditar ? 'Guardar cambios' : 'Registrar vehículo',
      isSubmitting: _submitted,
      onSubmit: _submit,
      child: Column(
        children: [
                    _buildSectionTitle('Identificación Básica'),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _placaCtrl,
                            textCapitalization: TextCapitalization.characters,
                            decoration: _deco(
                              'Placa / Patente',
                              Icons.badge_outlined,
                            ),
                            validator: _validateRequired,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _anioCtrl,
                            keyboardType: TextInputType.number,
                            decoration: _deco(
                              'Año',
                              Icons.calendar_today_outlined,
                            ),
                            validator: (val) => _validatePositiveInt(
                              val,
                              min: 1950,
                              max: DateTime.now().year + 2,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _colorCtrl,
                            decoration: _deco(
                              'Color',
                              Icons.color_lens_outlined,
                            ),
                            validator: _validateRequired,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _pasajerosCtrl,
                            keyboardType: TextInputType.number,
                            decoration: _deco(
                              'Pasajeros',
                              Icons.groups_outlined,
                            ),
                            validator: (val) => _validatePositiveInt(val, min: 1),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<BusModelo>(
                      initialValue: _modeloSel,
                      isExpanded: true,
                      hint: const Text('Seleccione Modelo'),
                      decoration: _deco(
                        'Modelo de Vehículo',
                        Icons.model_training,
                      ),
                      items: widget.modelos
                          .map(
                            (m) => DropdownMenuItem(
                              value: m,
                              child: Text(
                                '${m.marcaNombre} ${m.nombre}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      validator: (m) =>
                          m == null ? 'Seleccione un modelo' : null,
                      onChanged: (m) => setState(() => _modeloSel = m),
                    ),

                    const SizedBox(height: 20),
                    _buildSectionTitle('Combustible y Rendimiento'),
                    DropdownButtonFormField<BusTipoCombustible>(
                      initialValue: _combustibleSel,
                      isExpanded: true,
                      hint: const Text('Tipo de Combustible'),
                      decoration: _deco(
                        'Combustible',
                        Icons.local_gas_station_outlined,
                      ),
                      items: widget.combustibles
                          .map(
                            (c) => DropdownMenuItem(
                              value: c,
                              child: Text(
                                c.nombre,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      validator: (c) =>
                          c == null ? 'Seleccione un combustible' : null,
                      onChanged: (c) => setState(() => _combustibleSel = c),
                    ),
                    const SizedBox(height: 12),

                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _tanqueCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: _deco(
                              'Capacidad (Lts)',
                              Icons.opacity_outlined,
                            ),
                            validator: (val) =>
                                _validateDouble(val, strictlyPositive: true),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _consumoCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: _deco(
                              'Consumo (L/Km)',
                              Icons.speed_outlined,
                            ),
                            validator: (val) =>
                                _validateDouble(val, strictlyPositive: true),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _pesoCtrl,
                            keyboardType: TextInputType.number,
                            decoration: _deco('Peso del Vehiculo', Icons.scale),
                            validator: (val) => _validatePositiveInt(val, min: 1),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _bocasCtrl,
                            keyboardType: TextInputType.number,
                            decoration: _deco(
                              'Cilindros',
                              Icons.engineering_outlined,
                            ),
                            validator: (val) => _validatePositiveInt(val, min: 1),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 20),
                    _buildSectionTitle('Odómetro y Asignación'),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _kmCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: _deco('KM Actual', Icons.timeline),
                            validator: (val) => _validateDouble(val, min: 0),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _kmMaintCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: _deco(
                              'Próx. Manto (KM)',
                              Icons.build_circle_outlined,
                            ),
                            validator: (val) => _validateDouble(val, min: 0),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    DropdownButtonFormField<int>(
                      initialValue: _sedeSelId,
                      isExpanded: true,
                      hint: const Text('Seleccione Sede'),
                      decoration: _deco('Sede', Icons.business_outlined),
                      items: widget.sedes
                          .map((s) {
                            final id = _parseId(s['id']);
                            if (id == null) return null;
                            return DropdownMenuItem(
                              value: id,
                              child: Text(
                                (s['nombre'] ?? '').toString(),
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          })
                          .whereType<DropdownMenuItem<int>>()
                          .toList(),
                      validator: (id) =>
                          id == null ? 'Seleccione una sede' : null,
                      onChanged: (id) => setState(() => _sedeSelId = id),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _estadoSel,
                      isExpanded: true,
                      hint: const Text('Seleccione Estado'),
                      decoration: _deco(
                        'Estado Inicial',
                        Icons.traffic_outlined,
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'disponible',
                          child: Text('Disponible'),
                        ),
                        DropdownMenuItem(
                          value: 'en_ruta',
                          child: Text('En Ruta'),
                        ),
                        DropdownMenuItem(
                          value: 'mantenimiento',
                          child: Text('Mantenimiento'),
                        ),
                      ],
                      validator: (est) =>
                          est == null ? 'Seleccione un estado' : null,
                      onChanged: (est) => setState(() => _estadoSel = est),
                    ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 4),
      child: Row(
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: _red,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Divider(color: _red.withValues(alpha: 0.2), thickness: 1),
          ),
        ],
      ),
    );
  }
}
