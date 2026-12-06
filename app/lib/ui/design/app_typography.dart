import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Nunito, driven by its variable `wght` axis so the scale can use the weights
/// the type ramp actually asks for (450, 550, 650, 750, 800) instead of being
/// snapped to 400/500/600/700.
class AppType {
  static const _family = 'Nunito';

  /// Digits that sit in a column must not jitter. Applied to every numeric
  /// readout: steps, HR, VO2 max, TSB/ATL/CTL, race times, durations, dates.
  static const tabular = <FontFeature>[FontFeature.tabularFigures()];

  static TextStyle _style({
    required double size,
    required double weight,
    double? tracking,
    double? height,
    Color? color,
    bool tabular = false,
    bool italic = false,
  }) {
    final base = GoogleFonts.nunito(
      fontSize: size,
      height: height,
      letterSpacing: tracking,
      color: color,
      fontStyle: italic ? FontStyle.italic : FontStyle.normal,
      fontWeight: _nearest(weight),
    );
    return base.copyWith(
      fontFamily: _family,
      fontFamilyFallback: const [_family],
      fontVariations: <FontVariation>[
        FontVariation('wght', weight),
        if (italic) const FontVariation('ital', 1),
      ],
      fontFeatures: tabular ? AppType.tabular : null,
    );
  }

  static FontWeight _nearest(double w) {
    final index = ((w - 100) / 100).round().clamp(1, 9);
    return FontWeight.values[index];
  }

  /// The one number that matters on a screen: 36–42sp, 750–800, tight tracking.
  static TextStyle hero(Color color, {double size = 38, double weight = 780}) =>
      _style(
        size: size,
        weight: weight,
        tracking: -0.8,
        height: 1.05,
        color: color,
        tabular: true,
      );

  static TextStyle screenTitle(Color color) =>
      _style(size: 27, weight: 760, tracking: -0.4, height: 1.15, color: color);

  static TextStyle sectionHeader(Color color) =>
      _style(size: 17, weight: 720, tracking: -0.2, color: color);

  static TextStyle cardTitle(Color color) =>
      _style(size: 15.5, weight: 660, tracking: -0.1, color: color);

  static TextStyle rowTitle(Color color) =>
      _style(size: 15, weight: 640, color: color);

  static TextStyle body(Color color, {double size = 14.5}) =>
      _style(size: size, weight: 470, height: 1.4, color: color);

  static TextStyle caption(Color color, {double size = 12.5}) =>
      _style(size: size, weight: 560, height: 1.3, color: color);

  /// A number in a data position (stat strips, table cells, badges).
  static TextStyle numeric(Color color, {double size = 15, double weight = 650}) =>
      _style(size: size, weight: weight, height: 1.15, color: color, tabular: true);

  static TextStyle label(Color color, {double size = 12}) =>
      _style(size: size, weight: 620, height: 1.2, color: color);
}
