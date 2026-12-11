import 'package:flutter/material.dart';
import 'bus_stats_bar.dart';

/// Unified CRUD list scaffold for Bus catalog screens (search bar, stats bar,
/// loading/error/empty states, pull-to-refresh list, and create FAB).
class BusCatalogScaffold<T> extends StatelessWidget {
  final TextEditingController searchController;
  final String searchHint;
  final Widget? headerBottom;
  final List<BusStatItem> stats;
  final double statsGap;
  final double statsVerticalPadding;
  final double statsValueFontSize;
  final double statsLabelFontSize;
  final bool isLoading;
  final String? error;
  final VoidCallback onRetry;
  final Future<void> Function() onRefresh;
  final List<T> items;
  final IconData emptyIcon;
  final String emptyMessage;
  final Widget Function(BuildContext context, T item, bool isDark) itemBuilder;
  final String fabHeroTag;
  final String fabLabel;
  final VoidCallback? onCreate;
  final EdgeInsetsGeometry listPadding;

  static const _red = Color(0xFFB71C1C);

  const BusCatalogScaffold({
    super.key,
    required this.searchController,
    required this.searchHint,
    this.headerBottom,
    required this.stats,
    this.statsGap = 8,
    this.statsVerticalPadding = 10,
    this.statsValueFontSize = 20,
    this.statsLabelFontSize = 11,
    required this.isLoading,
    required this.error,
    required this.onRetry,
    required this.onRefresh,
    required this.items,
    required this.emptyIcon,
    required this.emptyMessage,
    required this.itemBuilder,
    required this.fabHeroTag,
    required this.fabLabel,
    required this.onCreate,
    this.listPadding = const EdgeInsets.fromLTRB(16, 12, 16, 100),
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF121212) : const Color(0xFFF5F5F5);

    return Scaffold(
      backgroundColor: bg,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: fabHeroTag,
        onPressed: onCreate,
        backgroundColor: _red,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: Text(
          fabLabel,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: Column(
        children: [
          Container(
            color: _red,
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              headerBottom != null ? 12 : 16,
            ),
            child: Column(
              children: [
                TextField(
                  controller: searchController,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    hintText: searchHint,
                    hintStyle: const TextStyle(color: Colors.white60),
                    prefixIcon: const Icon(Icons.search, color: Colors.white70),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.15),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
                if (headerBottom != null) ...[
                  const SizedBox(height: 10),
                  headerBottom!,
                ],
              ],
            ),
          ),
          BusStatsBar(
            items: stats,
            horizontalGap: statsGap,
            verticalPadding: statsVerticalPadding,
            valueFontSize: statsValueFontSize,
            labelFontSize: statsLabelFontSize,
          ),
          Expanded(child: _buildBody(context, isDark)),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, bool isDark) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off_rounded, size: 48, color: Colors.grey),
              const SizedBox(height: 12),
              Text(error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              TextButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    if (items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(emptyIcon, size: 48, color: Colors.grey[400]),
            const SizedBox(height: 12),
            Text(
              emptyMessage,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey[500]),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      color: _red,
      child: ListView.builder(
        padding: listPadding,
        itemCount: items.length,
        itemBuilder: (ctx, i) => itemBuilder(ctx, items[i], isDark),
      ),
    );
  }
}
