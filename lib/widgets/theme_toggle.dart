import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ThemeToggle extends StatelessWidget {
  final bool isDark;
  final VoidCallback onToggle;
  static const _red = Color(0xFFB71C1C);

  const ThemeToggle({
    super.key,
    required this.isDark,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        onToggle();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        width: 52,
        height: 28,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: isDark ? _red : const Color(0xFFE0E0E0),
        ),
        child: Stack(
          children: [
            const Positioned(
              left: 6,
              top: 5,
              child: Icon(
                Icons.nightlight_round,
                size: 16,
                color: Colors.white,
              ),
            ),
            const Positioned(
              right: 6,
              top: 5,
              child: Icon(
                Icons.wb_sunny_rounded,
                size: 16,
                color: Color(0xFF999999),
              ),
            ),
            AnimatedPositioned(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeInOutCubic,
              left: isDark ? 4 : 24,
              top: 3,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.2),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
