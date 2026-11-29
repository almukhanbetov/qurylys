import 'package:flutter/material.dart';

/// QURYLYS palette, the same values as the web version (frontend globals.css).
abstract final class Brand {
  static const c50 = Color(0xFFF2F8F5);
  static const c100 = Color(0xFFE5F1EB);
  static const c200 = Color(0xFFC8E0D4);
  static const c300 = Color(0xFF9BC6B2);
  static const c400 = Color(0xFF64A287);
  static const c500 = Color(0xFF3C8469);
  static const c600 = Color(0xFF2B7760);
  static const c700 = Color(0xFF216B54);
  static const c800 = Color(0xFF1A5442);
  static const c900 = Color(0xFF123D32);
  static const c950 = Color(0xFF0C2A22);
}

abstract final class Neutral {
  static const c50 = Color(0xFFF5F7F5);
  static const c100 = Color(0xFFE6EBE8);
  static const c200 = Color(0xFFD5DCD8);
  static const c300 = Color(0xFFB8C2BD);
  static const c400 = Color(0xFF7D8A83);
  static const c500 = Color(0xFF5F6C65);
  static const c600 = Color(0xFF4C5852);
  static const c700 = Color(0xFF38443E);
  static const c800 = Color(0xFF2A362F);
  static const c900 = Color(0xFF1F2A25);
}

/// Surfaces of the light theme: a cool grey page under white blocks.
abstract final class Surfaces {
  static const page = Color(0xFFF2F4F3);
  static const card = Colors.white;

  /// Filled inputs, image placeholders, quiet chips.
  static const field = Color(0xFFF0F3F1);
  static const line = Color(0xFFE4E9E6);
}

/// Gold accent: brand marks, the demo badge, highlights. Never body text on
/// white (contrast); use [goldInk] for gold-coloured text.
abstract final class Gold {
  static const c400 = Color(0xFFE7B44E);
  static const c100 = Color(0xFFFBF0D9);
  static const goldInk = Color(0xFF8A5E12);
}

/// Error tones for states and reasons; the ink passes 4.5:1 on white.
abstract final class Danger {
  static const bg = Color(0xFFFDECEA);
  static const ink = Color(0xFF9F1C14);
}

abstract final class Space {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;

  /// Side gutter of every screen.
  static const page = 16.0;

  /// Gap between product tiles and between blocks of a screen.
  static const gap = 10.0;
}

/// Small radii: calm, dense, not "bubbly".
abstract final class Radii {
  static const xs = 6.0;
  static const sm = 8.0;
  static const md = 10.0;
  static const lg = 12.0;
  static const pill = 999.0;
}

/// Smallest comfortable touch target (Material: 48 dp).
const double minTap = 48;

/// Short, unobtrusive motion.
abstract final class Motion {
  static const fast = Duration(milliseconds: 150);
  static const normal = Duration(milliseconds: 220);
}
