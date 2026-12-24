import 'package:flutter/material.dart';

import '../../domain/solid/studio.dart';
import '../theme/app_theme.dart';

/// The colours of the welcome page: the application's own deep green and
/// cream, as they are on its bars, its buttons and its launch, and no other.
///
/// Fixed rather than following the appearance, as the launch before it is:
/// it is the application's front door, and looks the same to everybody.
abstract final class WelcomeLook {
  /// The house green the page is, the one the launch ends on.
  static const ground = AppTheme.primary;

  /// Cream: the button to press first, the pen, the leaf in the mark and
  /// every size — with the house green written on it.
  static const cream = AppTheme.accent;
  static const onCream = AppTheme.primary;

  /// The second button: the ground, lifted.
  static const raised = Color(0xFF14594F);

  static const title = Colors.white;
  static const words = Color(0xFFC9DBD5);
  static const quiet = Color(0xFF9DB9B1);

  /// A dot for a page that is not the one shown.
  static const dot = Color(0xFF4F827A);

  /// What the designs stand in here: the page's own green, lit behind them
  /// and falling back to the ground at the edges. The 3D view's studio
  /// stays neutral; this is a page of the application, not a place to judge
  /// a finish in.
  static const studio = Studio(
    backdropTop: 0xFF054B42,
    backdropBottom: 0xFF013E37,
    glow: 0xFF2A7A6C,
    corner: 0xFF013029,
    polish: 0.3,
    lines: 0xFFFFFFFF,
    majorLines: 0.14,
    minorLines: 0.05,
  );
}
