import 'package:flutter/material.dart';

/// Data descriptor for a single metric chip in [BusStatsBar].
class BusStatItem {
  final String label;
  final int value;
  final Color color;

  const BusStatItem({
    required this.label,
    required this.value,
    required this.color,
  });
}

/// Horizontal row of equally sized stat chips used across Bus catalog screens.
class BusStatsBar extends StatelessWidget {
  final List<BusStatItem> items;
  final double horizontalGap;
  final double verticalPadding;
  final double valueFontSize;
  final double labelFontSize;

  const BusStatsBar({
    super.key,
    required this.items,
    this.horizontalGap = 8,
    this.verticalPadding = 10,
    this.valueFontSize = 20,
    this.labelFontSize = 11,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? const Color(0xFF1E1E1E) : Colors.white;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) SizedBox(width: horizontalGap),
            Expanded(
              child: _StatChip(
                item: items[i],
                cardColor: cardColor,
                verticalPadding: verticalPadding,
                valueFontSize: valueFontSize,
                labelFontSize: labelFontSize,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  final BusStatItem item;
  final Color cardColor;
  final double verticalPadding;
  final double valueFontSize;
  final double labelFontSize;

  const _StatChip({
    required this.item,
    required this.cardColor,
    required this.verticalPadding,
    required this.valueFontSize,
    required this.labelFontSize,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(vertical: verticalPadding),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 4,
          ),
        ],
      ),
      child: Column(
        children: [
          Text(
            '${item.value}',
            style: TextStyle(
              fontSize: valueFontSize,
              fontWeight: FontWeight.w800,
              color: item.color,
            ),
          ),
          Text(
            item.label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: labelFontSize,
              color: const Color(0xFF888888),
            ),
          ),
        ],
      ),
    );
  }
}
