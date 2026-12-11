import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'service/bus_brand_service.dart';
import 'model/bus_brand_model.dart';
import 'utils/json_parse.dart';
import 'widgets/common/bus_catalog_scaffold.dart';
import 'widgets/common/bus_stats_bar.dart';
import 'widgets/bus_brand_card.dart';
import 'widgets/bus_brand_formsheet.dart';

class BusMarcaScreen extends StatefulWidget {
  const BusMarcaScreen({super.key});

  @override
  State<BusMarcaScreen> createState() => _BusMarcaScreenState();
}

class _BusMarcaScreenState extends State<BusMarcaScreen> {
  static const _red = Color(0xFFB71C1C);
  List<BusMarca> _marcas = [];
  List<BusMarca> _filtradas = [];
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
      final data = await BusMarcaService.getAll();

      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _marcas = data;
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
      _filtradas = q.isEmpty
          ? List<BusMarca>.from(_marcas)
          : _marcas.where((m) => m.nombre.toLowerCase().contains(q)).toList();
    });
  }

  Future<void> _crearOEditar({BusMarca? marca}) async {
    if (_mutando) return;
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MarcaFormSheet(marca: marca),
    );
    if (result == null || !mounted) return;

    setState(() => _mutando = true);
    try {
      if (marca == null) {
        final nueva = await BusMarcaService.create(result);
        if (!mounted) return;
        setState(() {
          _marcas.add(nueva);
        });
        _filtrar();
        BusMarcaService.notifyChanged();
        _snack('Marca "${nueva.nombre}" creada.', success: true);
      } else {
        final actualizada = await BusMarcaService.update(marca.id, result);
        if (!mounted) return;
        setState(() {
          final i = _marcas.indexWhere((m) => m.id == marca.id);
          if (i != -1) _marcas[i] = actualizada;
        });
        _filtrar();
        BusMarcaService.notifyChanged();
        _snack('Marca actualizada.', success: true);
      }
    } catch (e) {
      _snack(JsonParse.formatError(e));
    } finally {
      if (mounted) setState(() => _mutando = false);
    }
  }

  Future<void> _toggle(BusMarca marca) async {
    if (_mutando) return;
    setState(() => _mutando = true);
    try {
      await BusMarcaService.toggle(marca.id);
      if (!mounted) return;
      setState(() {
        final i = _marcas.indexWhere((m) => m.id == marca.id);
        if (i != -1) _marcas[i] = marca.copyWith(estado: !marca.estado);
      });
      _filtrar();
      BusMarcaService.notifyChanged();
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
    final activas = _marcas.where((m) => m.estado).length;
    final inactivas = _marcas.length - activas;

    return BusCatalogScaffold<BusMarca>(
      searchController: _searchCtrl,
      searchHint: 'Buscar marca...',
      stats: [
        BusStatItem(
          label: 'Total',
          value: _marcas.length,
          color: const Color(0xFF1565C0),
        ),
        BusStatItem(
          label: 'Activas',
          value: activas,
          color: const Color(0xFF2E7D32),
        ),
        BusStatItem(
          label: 'Inactivas',
          value: inactivas,
          color: const Color(0xFF757575),
        ),
      ],
      isLoading: _cargando,
      error: _error,
      onRetry: _cargar,
      onRefresh: _cargar,
      items: _filtradas,
      emptyIcon: Icons.directions_car_outlined,
      emptyMessage: _searchCtrl.text.trim().isEmpty
          ? 'No hay marcas registradas.'
          : 'Sin resultados para "${_searchCtrl.text}".',
      fabHeroTag: 'fab_marca',
      fabLabel: 'Nueva Marca',
      onCreate: _mutando ? null : () => _crearOEditar(),
      itemBuilder: (_, marca, isDark) => MarcaCard(
        marca: marca,
        isDark: isDark,
        onEdit: () => _crearOEditar(marca: marca),
        onToggle: () => _toggle(marca),
      ),
    );
  }
}