import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'model/bus_vehicle_model.dart';
import 'model/bus_model.dart';
import 'model/bus_fuel_type_model.dart';
import 'service/bus_vehicle_service.dart';
import 'service/bus_model_service.dart';
import 'service/bus_fuel_type_service.dart';
import 'utils/json_parse.dart';
import 'widgets/common/bus_catalog_scaffold.dart';
import 'widgets/common/bus_stats_bar.dart';
import 'widgets/bus_vehicle_card.dart';
import 'widgets/bus_vehicle_formsheet.dart';

class BusVehicleScreen extends StatefulWidget {
  const BusVehicleScreen({super.key});

  @override
  State<BusVehicleScreen> createState() => _BusVehicleScreenState();
}

class _BusVehicleScreenState extends State<BusVehicleScreen> {
  static const _red = Color(0xFFB71C1C);

  List<BusVehiculo> _vehiculos = [];
  List<BusVehiculo> _filtrados = [];
  List<BusModelo> _modelos = [];
  List<BusTipoCombustible> _combustibles = [];
  List<Map<String, dynamic>> _sedes = [];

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
    BusModeloService.changed.addListener(_onDependencyChanged);
    BusTipoCombustibleService.changed.addListener(_onDependencyChanged);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    BusModeloService.changed.removeListener(_onDependencyChanged);
    BusTipoCombustibleService.changed.removeListener(_onDependencyChanged);
    super.dispose();
  }

  void _onDependencyChanged() {
    if (mounted) _cargar();
  }

  Future<void> _cargar() async {
    if (!mounted) return;
    final seq = ++_loadSeq;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        BusVehiculoService.getAll(),
        BusVehiculoService.getModelos(),
        BusVehiculoService.getCombustibles(),
        BusVehiculoService.getSedes(),
      ]);

      if (!mounted || seq != _loadSeq) return;

      setState(() {
        _vehiculos = results[0] as List<BusVehiculo>;
        _modelos = results[1] as List<BusModelo>;
        _combustibles = results[2] as List<BusTipoCombustible>;
        _sedes = results[3] as List<Map<String, dynamic>>;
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
      if (q.isEmpty) {
        _filtrados = List<BusVehiculo>.from(_vehiculos);
      } else {
        _filtrados = _vehiculos.where((v) {
          return v.placa.toLowerCase().contains(q) ||
              v.modeloNombre.toLowerCase().contains(q) ||
              v.marcaNombre.toLowerCase().contains(q) ||
              v.color.toLowerCase().contains(q);
        }).toList();
      }
    });
  }

  Future<void> _crearOEditar({BusVehiculo? vehiculo}) async {
    if (_mutando) return;
    if (_modelos.isEmpty || _combustibles.isEmpty) {
      _snack(
        'Asegúrese de tener marcas, modelos y combustibles cargados primero.',
      );
      return;
    }

    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => VehicleFormSheet(
        vehiculo: vehiculo,
        modelos: _modelos,
        combustibles: _combustibles,
        sedes: _sedes,
      ),
    );
    if (result == null || !mounted) return;

    setState(() => _mutando = true);
    try {
      if (vehiculo == null) {
        final nuevo = await BusVehiculoService.create(result);
        if (!mounted) return;
        setState(() {
          _vehiculos.add(nuevo);
        });
        _filtrar();
        _snack('Vehículo [${nuevo.placa}] registrado.', success: true);
      } else {
        final actualizado = await BusVehiculoService.update(
          vehiculo.id,
          result,
        );
        if (!mounted) return;
        setState(() {
          final i = _vehiculos.indexWhere((v) => v.id == vehiculo.id);
          if (i != -1) _vehiculos[i] = actualizado;
        });
        _filtrar();
        _snack('Vehículo actualizado con éxito.', success: true);
      }
    } catch (e) {
      _snack(JsonParse.formatError(e));
    } finally {
      if (mounted) setState(() => _mutando = false);
    }
  }

  Future<void> _toggle(BusVehiculo vehiculo) async {
    if (_mutando) return;
    setState(() => _mutando = true);
    try {
      await BusVehiculoService.toggle(vehiculo.id);
      if (!mounted) return;
      setState(() {
        final i = _vehiculos.indexWhere((v) => v.id == vehiculo.id);
        if (i != -1) {
          _vehiculos[i] = vehiculo.copyWith(
            activo: !vehiculo.activo,
            estado: !vehiculo.activo ? 'disponible' : 'inactivo',
          );
        }
      });
      _filtrar();
      HapticFeedback.lightImpact();
    } catch (e) {
      _snack(JsonParse.formatError(e));
    } finally {
      if (mounted) setState(() => _mutando = false);
    }
  }

  Future<void> _eliminar(BusVehiculo vehiculo) async {
    if (_mutando) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('¿Eliminar Vehículo?'),
        content: Text(
          'Se removerá la placa "${vehiculo.placa}" del sistema de manera irreversible.',
        ),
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
      await BusVehiculoService.delete(vehiculo.id);
      if (!mounted) return;
      setState(() {
        _vehiculos.removeWhere((v) => v.id == vehiculo.id);
      });
      _filtrar();
      _snack('Vehículo eliminado permanentemente.', success: true);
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
    final disponibles =
        _vehiculos.where((v) => v.estado == 'disponible' && v.activo).length;
    final enRuta = _vehiculos.where((v) => v.estado == 'en_ruta').length;
    final taller = _vehiculos.where((v) => v.estado == 'mantenimiento').length;

    return BusCatalogScaffold<BusVehiculo>(
      searchController: _searchCtrl,
      searchHint: 'Buscar por placa, modelo o marca...',
      stats: [
        BusStatItem(
          label: 'Total',
          value: _vehiculos.length,
          color: const Color(0xFF1565C0),
        ),
        BusStatItem(
          label: 'Dispo.',
          value: disponibles,
          color: const Color(0xFF2E7D32),
        ),
        BusStatItem(
          label: 'En Ruta',
          value: enRuta,
          color: const Color(0xFFEF6C00),
        ),
        BusStatItem(
          label: 'Taller',
          value: taller,
          color: const Color(0xFFC62828),
        ),
      ],
      statsGap: 6,
      statsVerticalPadding: 8,
      statsValueFontSize: 16,
      statsLabelFontSize: 10,
      isLoading: _cargando,
      error: _error,
      onRetry: _cargar,
      onRefresh: _cargar,
      items: _filtrados,
      emptyIcon: Icons.directions_bus_outlined,
      emptyMessage: _searchCtrl.text.trim().isEmpty
          ? 'No hay vehículos registrados.'
          : 'Sin resultados para la búsqueda.',
      listPadding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      fabHeroTag: 'fab_bus_vehicle',
      fabLabel: 'Nuevo Vehículo',
      onCreate: _mutando ? null : () => _crearOEditar(),
      itemBuilder: (_, vehiculo, isDark) => VehicleCard(
        vehiculo: vehiculo,
        isDark: isDark,
        onEdit: () => _crearOEditar(vehiculo: vehiculo),
        onToggle: () => _toggle(vehiculo),
        onDelete: () => _eliminar(vehiculo),
      ),
    );
  }
}
