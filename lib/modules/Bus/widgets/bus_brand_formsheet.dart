import 'package:flutter/material.dart';
import '../model/bus_brand_model.dart';
import 'common/bus_form_sheet_shell.dart';

class MarcaFormSheet extends StatefulWidget {
  final BusMarca? marca;

  const MarcaFormSheet({super.key, this.marca});

  @override
  State<MarcaFormSheet> createState() => MarcaFormSheetState();
}

class MarcaFormSheetState extends State<MarcaFormSheet> {
  static const _red = Color(0xFFB71C1C);
  late TextEditingController _ctrl;
  bool _submitted = false;
  String? _fieldError;

  bool get _esEditar => widget.marca != null;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.marca?.nombre ?? '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_submitted) return;
    final nombre = _ctrl.text.trim();
    if (nombre.isEmpty) {
      setState(() => _fieldError = 'El nombre es requerido.');
      return;
    }
    if (nombre.length > 100) {
      setState(() => _fieldError = 'Máximo 100 caracteres.');
      return;
    }
    _submitted = true;
    Navigator.pop(context, nombre);
  }

  @override
  Widget build(BuildContext context) {
    return BusFormSheetShell(
      title: _esEditar ? 'Editar Marca' : 'Nueva Marca',
      subtitle: _esEditar
          ? 'Modifica el nombre de la marca.'
          : 'Agrega una nueva marca de vehículo.',
      submitLabel: _esEditar ? 'Guardar cambios' : 'Crear marca',
      isSubmitting: _submitted,
      onSubmit: _submit,
      child: TextField(
        controller: _ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        onChanged: (_) {
          if (_fieldError != null) setState(() => _fieldError = null);
        },
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: 'Nombre de la marca',
          hintText: 'Ej: Toyota, Mercedes-Benz',
          errorText: _fieldError,
          prefixIcon: const Icon(Icons.directions_car_outlined),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: _red, width: 2),
          ),
        ),
      ),
    );
  }
}