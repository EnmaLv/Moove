import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'model/bus_brand_model.dart';
import 'model/bus_model.dart';
import 'service/bus_brand_service.dart';
import 'service/bus_model_service.dart';
import 'utils/json_parse.dart';
import 'widgets/common/bus_catalog_scaffold.dart';
import 'widgets/common/bus_stats_bar.dart';
import 'widgets/bus_model_card.dart';
import 'widgets/bus_model_formsheet.dart';
import 'widgets/bus_model_filter_chip.dart';

class BusModeloScreen extends StatefulWidget {
  const BusModeloScreen({super.key});

  @override
  State<BusModeloScreen> createState() => _BusModeloScreenState();
}

class _BusModeloScreenState extends State<BusModeloScreen> {
  static const _red = Color(0xFFB71C1C);

  List<BusModelo> _modelos = [];
  List<BusModelo> _filtrados = [];
  List<BusMarca> _marcas = [];
  bool _cargando = true;
  bool _mutando = false;
  int _loadSeq = 0;
  String? _error;
  String? _filtroMarcaId;
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _cargar();
    _searchCtrl.addListener(_filtrar);
    BusMarcaService.changed.addListener(_onMarcasChanged);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    BusMarcaService.changed.removeListener(_onMarcasChanged);
    super.dispose();
  }

  void _onMarcasChanged() {
    if (mounted) {
      _cargar();
    }
  }

  Future<void> _cargar() async {
    if (!mounted) return;
    final seq = ++_loadSeq;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final (modelos, marcas) = await (
        BusModeloService.getAll(),
        BusModeloService.getMarcas(),
      ).wait;

      if (!mounted || seq != _loadSeq) return;

      setState(() {
        _modelos = modelos;
        _marcas = marcas.where((m) => m.estado).toList();
      });

      _filtrar();
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() => _error = JsonParse.formatError(e));
    } finally {
      if (mounted && seq == _loadSeq) {
        setState(() => _cargando = false);
      }
    }
  }

  void _filtrar() {
    final q = _searchCtrl.text.trim().toLowerCase();
    setState(() {
      _filtrados = _modelos.where((m) {
        final coincideTexto =
            m.nombre.toLowerCase().contains(q) ||
            m.marcaNombre.toLowerCase().contains(q);
        final coincideMarca =
            _filtroMarcaId == null || m.marcaId.toString() == _filtroMarcaId;
        return coincideTexto && coincideMarca;
      }).toList();
    });
  }

  void _setFiltroMarca(String? id) {
    setState(() => _filtroMarcaId = id);
    _filtrar();
  }

  Future<void> _crearOEditar({BusModelo? modelo}) async {
    if (_mutando) return;
    if (_marcas.isEmpty) {
      _snack('Primero registra al menos una marca.');
      return;
    }

    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ModeloFormSheet(modelo: modelo, marcas: _marcas),
    );
    if (result == null || !mounted) return;

    final marcaId = result['marcaId'] as int;
    final nombre = result['nombre'] as String;

    setState(() => _mutando = true);
    try {
      if (modelo == null) {
        final nuevo = await BusModeloService.create(marcaId, nombre);
        if (!mounted) return;
        setState(() {
          _modelos.add(nuevo);
        });
        _filtrar();
        BusModeloService.notifyChanged();
        _snack('Modelo "${nuevo.nombre}" creado.', success: true);
      } else {
        final actualizado = await BusModeloService.update(
          modelo.id,
          marcaId,
          nombre,
        );
        if (!mounted) return;
        setState(() {
          final i = _modelos.indexWhere((m) => m.id == modelo.id);
          if (i != -1) _modelos[i] = actualizado;
        });
        _filtrar();
        BusModeloService.notifyChanged();
        _snack('Modelo actualizado.', success: true);
      }
    } catch (e) {
      _snack(JsonParse.formatError(e));
    } finally {
      if (mounted) setState(() => _mutando = false);
    }
  }

  Future<void> _toggle(BusModelo modelo) async {
    if (_mutando) return;
    setState(() => _mutando = true);
    try {
      await BusModeloService.toggle(modelo.id);
      if (!mounted) return;
      setState(() {
        final i = _modelos.indexWhere((m) => m.id == modelo.id);
        if (i != -1) _modelos[i] = modelo.copyWith(estado: !modelo.estado);
      });
      _filtrar();
      BusModeloService.notifyChanged();
      HapticFeedback.lightImpact();
    } catch (e) {
      _snack(JsonParse.formatError(e));
    } finally {
      if (mounted) setState(() => _mutando = false);
    }
  }

  Future<void> _eliminar(BusModelo modelo) async {
    if (_mutando) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('¿Eliminar modelo?'),
        content: Text('Se eliminará "${modelo.nombre}" permanentemente.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: _red),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _mutando = true);
    try {
      await BusModeloService.delete(modelo.id);
      if (!mounted) return;
      setState(() {
        _modelos.removeWhere((m) => m.id == modelo.id);
      });
      _filtrar();
      BusModeloService.notifyChanged();
      _snack('Modelo eliminado.', success: true);
    } catch (e) {
      _snack(JsonParse.formatError(e));
    } finally {
      if (mounted) setState(() => _mutando = false);
    }
  }

  void _snack(String msg, {bool success = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: success ? const Color(0xFF2E7D32) : _red,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activos = _modelos.where((m) => m.estado).length;
    final inactivos = _modelos.length - activos;

    return BusCatalogScaffold<BusModelo>(
      searchController: _searchCtrl,
      searchHint: 'Buscar modelo o marca...',
      headerBottom: _marcas.isEmpty
          ? null
          : SizedBox(
              height: 32,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  FiltroChip(
                    label: 'Todas',
                    activo: _filtroMarcaId == null,
                    onTap: () => _setFiltroMarca(null),
                  ),
                  ..._marcas.map(
                    (m) => FiltroChip(
                      label: m.nombre,
                      activo: _filtroMarcaId == m.id.toString(),
                      onTap: () => _setFiltroMarca(m.id.toString()),
                    ),
                  ),
                ],
              ),
            ),
      stats: [
        BusStatItem(
          label: 'Total',
          value: _modelos.length,
          color: const Color(0xFF1565C0),
        ),
        BusStatItem(
          label: 'Activos',
          value: activos,
          color: const Color(0xFF2E7D32),
        ),
        BusStatItem(
          label: 'Inactivos',
          value: inactivos,
          color: const Color(0xFF757575),
        ),
        BusStatItem(
          label: 'Marcas',
          value: _marcas.length,
          color: const Color(0xFF6A1B9A),
        ),
      ],
      statsValueFontSize: 18,
      statsLabelFontSize: 10,
      isLoading: _cargando,
      error: _error,
      onRetry: _cargar,
      onRefresh: _cargar,
      items: _filtrados,
      emptyIcon: Icons.car_repair_outlined,
      emptyMessage: _searchCtrl.text.trim().isEmpty && _filtroMarcaId == null
          ? 'No hay modelos registrados.'
          : 'Sin resultados para la búsqueda.',
      fabHeroTag: 'fab_bus_modelo',
      fabLabel: 'Nuevo Modelo',
      onCreate: _mutando ? null : () => _crearOEditar(),
      itemBuilder: (_, modelo, isDark) => ModeloCard(
        modelo: modelo,
        isDark: isDark,
        onEdit: () => _crearOEditar(modelo: modelo),
        onToggle: () => _toggle(modelo),
        onDelete: () => _eliminar(modelo),
      ),
    );
  }
}
