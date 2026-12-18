import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum Brand {
  connecto('Connecto', Color(0xFF3757CF), Icons.forum_outlined),
  demoB('Connecto B', Color(0xFFBA3563), Icons.chat_bubble_outline),
  demoC('Connecto C', Color(0xFF13766F), Icons.play_circle_outline);

  const Brand(this.title, this.seedColor, this.mark);

  final String title;
  final Color seedColor;
  final IconData mark;

  static String get configuredFlavor =>
      appFlavor ?? const String.fromEnvironment('CONNECTO_BRAND');

  static Brand get current => switch (configuredFlavor) {
    'brandB' || 'brandb' || 'demo_b' => Brand.demoB,
    'brandC' || 'brandc' || 'demo_c' => Brand.demoC,
    _ => Brand.connecto,
  };
}
