// Envoy brandmark from `.assets/brand` (copied/rasterized into
// `assets/brand/`, never redrawn): the light master in light mode,
// the ledger dark variant in dark mode.

import 'package:flutter/material.dart';

class Brandmark extends StatelessWidget {
  const Brandmark({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Image.asset(
      dark
          ? 'assets/brand/brandmark_dark.png'
          : 'assets/brand/brandmark_light.png',
      width: size,
      height: size,
      semanticLabel: 'Envoy brandmark',
    );
  }
}
