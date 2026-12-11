import 'package:flutter/material.dart';
import '../model/bus_model.dart';
import '../model/bus_brand_model.dart';
import 'common/bus_form_sheet_shell.dart';

class ModeloFormSheet extends StatefulWidget {
  final BusModelo? modelo;
  final List<BusMarca> marcas;
  const ModeloFormSheet({super.key, this.modelo, required this.marcas});

  @override
  State<ModeloFormSheet> createState() => ModeloFormSheetState();
}

class ModeloFormSheetState extends State<ModeloFormSheet> {
  static const _red = Color(0xFFB71C1C);
  late TextEditingController _ctrl;
  BusMarca? _marcaSeleccionada;
  bool _submitted = false;
  String? _fieldErrorNombre;
  String? _fieldErrorMarca;

  bool get _esEditar => widget.modelo != null;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.modelo?.nombre ?? '');
    if (widget.modelo != null) {
      _marcaSeleccionada = widget.marcas
          .where((m) => m.id == widget.modelo!.marcaId)
          .firstOrNull;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_submitted) return;
    final nombre = _ctrl.text.trim();
    String? errNombre;
    if (nombre.isEmpty) {
      errNombre = 'El nombre es requerido.';
    } else if (nombre.length > 100) {
      errNombre = 'Máximo 100 caracteres.';
    }
    final errMarca = _marcaSeleccionada == null ? 'Selecciona una marca.' : null;

    if (errNombre != null || errMarca != null) {
      setState(() {
        _fieldErrorNombre = errNombre;
        _fieldErrorMarca = errMarca;
      });
      return;
    }

    _submitted = true;
    Navigator.pop(context, {
      'marcaId': _marcaSeleccionada!.id,
      'nombre': nombre,
    });
  }

  @override
  Widget build(BuildContext context) {
    return BusFormSheetShell(
      title: _esEditar ? 'Editar Modelo' : 'Nuevo Modelo',
      subtitle: _esEditar
          ? 'Modifica los datos del modelo.'
          : 'Agrega un nuevo modelo de vehículo.',
      submitLabel: _esEditar ? 'Guardar cambios' : 'Crear modelo',
      isSubmitting: _submitted,
      onSubmit: _submit,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<BusMarca>(
            initialValue: _marcaSeleccionada,
            isExpanded: true,
            hint: const Text('Selecciona una marca'),
            decoration: InputDecoration(
              labelText: 'Marca',
              prefixIcon: const Icon(Icons.directions_car_outlined),
              errorText: _fieldErrorMarca,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: _red, width: 2),
              ),
            ),
            items: widget.marcas
                .map(
                  (m) => DropdownMenuItem(
                    value: m,
                    child: Text(m.nombre, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: (m) => setState(() {
              _marcaSeleccionada = m;
              _fieldErrorMarca = null;
            }),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _ctrl,
            autofocus: !_esEditar,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) {
              if (_fieldErrorNombre != null) {
                setState(() => _fieldErrorNombre = null);
              }
            },
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'Nombre del modelo',
              hintText: 'Ej: Coaster, Sprinter, HiAce',
              errorText: _fieldErrorNombre,
              prefixIcon: const Icon(Icons.car_repair_outlined),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: _red, width: 2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
