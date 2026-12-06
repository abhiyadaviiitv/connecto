import 'package:flutter/material.dart';

enum Brand {
  connecto('Connecto', Color(0xFF7454E8)),
  demoB('Connecto B', Color(0xFFBA3563)),
  demoC('Connecto C', Color(0xFF13766F));

  const Brand(this.title, this.seedColor);

  final String title;
  final Color seedColor;

  static Brand get current => switch (const String.fromEnvironment('CONNECTO_BRAND')) {
        'demo_b' => Brand.demoB,
        'demo_c' => Brand.demoC,
        _ => Brand.connecto,
      };
}
