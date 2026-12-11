import 'package:flutter/material.dart';
import '../model/bus_fuel_type_model.dart';
import 'common/bus_form_sheet_shell.dart';

class FuelTypeFormSheet extends StatefulWidget {
  final BusTipoCombustible? combustible;
  const FuelTypeFormSheet({super.key, this.combustible});

  @override
  State<FuelTypeFormSheet> createState() => _FuelTypeFormSheetState();
}

class _FuelTypeFormSheetState extends State<FuelTypeFormSheet> {
  static const _red = Color(0xFFB71C1C);
  late TextEditingController _nameCtrl;
  late TextEditingController _descCtrl;
  bool _submitted = false;
  String? _nameError;
  String? _descError;

  bool get _esEditar => widget.combustible != null;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.combustible?.nombre ?? '');
    _descCtrl = TextEditingController(
      text: widget.combustible?.descripcion == 'Ninguna'
          ? ''
          : widget.combustible?.descripcion ?? '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_submitted) return;
    final nombre = _nameCtrl.text.trim();
    final descripcion = _descCtrl.text.trim();

    String? nameErr;
    String? descErr;
    if (nombre.isEmpty) {
      nameErr = 'El nombre es requerido.';
    } else if (nombre.length > 100) {
      nameErr = 'Máximo 100 caracteres.';
    }
    if (descripcion.length > 255) {
      descErr = 'Máximo 255 caracteres.';
    }

    if (nameErr != null || descErr != null) {
      setState(() {
        _nameError = nameErr;
        _descError = descErr;
      });
      return;
    }

    _submitted = true;
    Navigator.pop(context, {
      'nombre': nombre,
      'descripcion': descripcion.isEmpty ? 'Ninguna' : descripcion,
    });
  }

  @override
  Widget build(BuildContext context) {
    return BusFormSheetShell(
      title: _esEditar ? 'Editar Combustible' : 'Nuevo Combustible',
      subtitle: _esEditar
          ? 'Modifica los parámetros del combustible.'
          : 'Agrega un nuevo tipo de combustible al sistema.',
      submitLabel: _esEditar ? 'Guardar cambios' : 'Crear combustible',
      isSubmitting: _submitted,
      onSubmit: _submit,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameCtrl,
            autofocus: !_esEditar,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
            decoration: InputDecoration(
              labelText: 'Nombre del combustible',
              hintText: 'Ej: Gasolina, Diésel, Gas Natural',
              errorText: _nameError,
              prefixIcon: const Icon(Icons.local_gas_station_outlined),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              focusedBorder: OutlineInputBorder(
                borderSide: const BorderSide(color: _red, width: 2),
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _descCtrl,
            maxLines: 2,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) {
              if (_descError != null) setState(() => _descError = null);
            },
            decoration: InputDecoration(
              labelText: 'Descripción / Observaciones (Opcional)',
              hintText: 'Escribe detalles adicionales...',
              errorText: _descError,
              prefixIcon: const Icon(Icons.description_outlined),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              focusedBorder: OutlineInputBorder(
                borderSide: const BorderSide(color: _red, width: 2),
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}