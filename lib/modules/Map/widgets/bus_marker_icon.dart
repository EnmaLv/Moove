import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../services/heading_helper.dart';

class BusMarkerIcon extends StatefulWidget {
  final double heading;
  final double size;
  final bool activo;
  final bool senalPerdida;
  final String assetPath;

  const BusMarkerIcon({
    super.key,
    required this.heading,
    this.size = 42,
    this.activo = true,
    this.senalPerdida = false,
    this.assetPath = 'assets/icons/Moove_Bus.svg',
  });

  @override
  State<BusMarkerIcon> createState() => _BusMarkerIconState();
}

class _BusMarkerIconState extends State<BusMarkerIcon> {
  late double _unwrappedHeading;

  @override
  void initState() {
    super.initState();
    _unwrappedHeading = widget.heading;
  }

  @override
  void didUpdateWidget(covariant BusMarkerIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.heading != widget.heading) {
      final actualNormalizado = ((_unwrappedHeading % 360) + 360) % 360;
      final delta = diferenciaAngularCorta(actualNormalizado, widget.heading);
      _unwrappedHeading += delta;
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget icon = SvgPicture.asset(
      widget.assetPath,
      width: widget.size,
      height: widget.size,
    );

    if (widget.senalPerdida) {
      icon = ColorFiltered(
        colorFilter: const ColorFilter.mode(Colors.grey, BlendMode.saturation),
        child: icon,
      );
    }

    if (widget.senalPerdida || !widget.activo) {
      icon = Opacity(
        opacity: widget.senalPerdida ? 0.45 : 0.55,
        child: icon,
      );
    }

    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: _unwrappedHeading),
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOut,
        builder: (context, value, child) {
          return Transform.rotate(
            angle: value * (math.pi / 180),
            child: child,
          );
        },
        child: icon,
      ),
    );
  }
}
