import 'package:flutter/material.dart';

/// The same app mark appears beside the name in Settings and the desktop rail.
class VelaAppIcon extends StatelessWidget {
  const VelaAppIcon({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.27),
      child: Image.asset(
        'assets/brand/vela.png',
        width: size,
        height: size,
        excludeFromSemantics: true,
      ),
    );
  }
}
