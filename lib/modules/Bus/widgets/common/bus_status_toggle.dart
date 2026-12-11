import 'package:flutter/material.dart';

/// Compact animated active/inactive switch used on Bus catalog cards.
class BusStatusToggle extends StatelessWidget {
  final bool active;
  final VoidCallback onTap;
  final double width;
  final double height;

  static const _red = Color(0xFFB71C1C);

  const BusStatusToggle({
    super.key,
    required this.active,
    required this.onTap,
    this.width = 38,
    this.height = 22,
  });

  @override
  Widget build(BuildContext context) {
    final knobSize = height - 4;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(height / 2),
          color: active ? _red : Colors.grey[300],
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 200),
          alignment: active ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.all(2),
            width: knobSize,
            height: knobSize,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}
