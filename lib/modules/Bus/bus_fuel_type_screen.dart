import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'service/bus_fuel_type_service.dart';
import 'model/bus_fuel_type_model.dart';
import 'utils/json_parse.dart';
import 'widgets/common/bus_catalog_scaffold.dart';
import 'widgets/common/bus_stats_bar.dart';
import 'widgets/bus_fuel_type_card.dart';
import 'widgets/bus_fuel_type_formsheet.dart';

class BusFuelTypeScreen extends StatefulWidget {
  const BusFuelTypeScreen({super.key});

  @override
  State<BusFuelTypeScreen> createState() => _BusFuelTypeScreenState();
}

class _BusFuelTypeScreenState extends State<BusFuelTypeScreen> {
  static const _red = Color(0xFFB71C1C);
  List<BusTipoCombustible> _combustibles = [];
  List<BusTipoCombustible> _filtrados = [];
  bool _cargando = true;
  bool _mutando = false;
  int _loadSeq = 0;
  String? _error;
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _cargar();
    _searchCtrl.addListener(_filtrar);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    if (!mounted) return;
    final seq = ++_loadSeq;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final data = await BusTipoCombustibleService.getAll();

      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _combustibles = data;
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
      _filtrados = q.isEmpty
          ? List<BusTipoCombustible>.from(_combustibles)
          : _combustibles
                .where((c) => c.nombre.toLowerCase().contains(q))
                .toList();
    });
  }

  Future<void> _crearOEditar({BusTipoCombustible? combustible}) async {
    if (_mutando) return;
    final result = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FuelTypeFormSheet(combustible: combustible),
    );
    if (result == null || !mounted) return;

    final nombre = result['nombre']!;
    final descripcion = result['descripcion']!;

    setState(() => _mutando = true);
    try {
      if (combustible == null) {
        final nuevo = await BusTipoCombustibleService.create(
          nombre,
          descripcion,
        );
        if (!mounted) return;
        setState(() {
          _combustibles.add(nuevo);
        });
        _filtrar();
        BusTipoCombustibleService.notifyChanged();
        _snack('Tipo de combustible "${nuevo.nombre}" creado.', success: true);
      } else {
        final actualizado = await BusTipoCombustibleService.update(
          combustible.id,
          nombre,
          descripcion,
        );
        if (!mounted) return;
        setState(() {
          final i = _combustibles.indexWhere((c) => c.id == combustible.id);
          if (i != -1) _combustibles[i] = actualizado;
        });
        _filtrar();
        BusTipoCombustibleService.notifyChanged();
        _snack('Combustible actualizado.', success: true);
      }
    } catch (e) {
      _snack(JsonParse.formatError(e));
    } finally {
      if (mounted) setState(() => _mutando = false);
    }
  }

  Future<void> _toggle(BusTipoCombustible combustible) async {
    if (_mutando) return;
    setState(() => _mutando = true);
    try {
      await BusTipoCombustibleService.toggle(combustible.id);
      if (!mounted) return;
      setState(() {
        final i = _combustibles.indexWhere((c) => c.id == combustible.id);
        if (i != -1) {
          _combustibles[i] = combustible.copyWith(estado: !combustible.estado);
        }
      });
      _filtrar();
      BusTipoCombustibleService.notifyChanged();
      HapticFeedback.lightImpact();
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
    final activos = _combustibles.where((c) => c.estado).length;
    final inactivos = _combustibles.length - activos;

    return BusCatalogScaffold<BusTipoCombustible>(
      searchController: _searchCtrl,
      searchHint: 'Buscar combustible...',
      stats: [
        BusStatItem(
          label: 'Total',
          value: _combustibles.length,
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
      ],
      isLoading: _cargando,
      error: _error,
      onRetry: _cargar,
      onRefresh: _cargar,
      items: _filtrados,
      emptyIcon: Icons.local_gas_station_outlined,
      emptyMessage: _searchCtrl.text.trim().isEmpty
          ? 'No hay combustibles registrados.'
          : 'Sin resultados para "${_searchCtrl.text}".',
      fabHeroTag: 'fab_bus_fuel',
      fabLabel: 'Nuevo Combustible',
      onCreate: _mutando ? null : () => _crearOEditar(),
      itemBuilder: (_, combustible, isDark) => FuelTypeCard(
        combustible: combustible,
        isDark: isDark,
        onEdit: () => _crearOEditar(combustible: combustible),
        onToggle: () => _toggle(combustible),
      ),
    );
  }
}