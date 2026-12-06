import 'package:flutter/material.dart';

/// Brand tokens. A strict four-colour system: sage prime, slate second,
/// amber third, and pure white highlight. Everything else (neutrals, zone
/// tones, sleep stages) is derived from those four, so no fifth hue can appear.
class Brand {
  /// #BDD9BF — sage. Fills, zones, marks on dark.
  static const prime = Color(0xFFBDD9BF);

  /// #2E4052 — slate. Ink, canvas, CTA.
  static const second = Color(0xFF2E4052);

  /// #FFC857 — amber. Warnings, attention, race emphasis.
  static const third = Color(0xFFFFC857);

  /// #FFFFFF — highlight. Text/marks on dark, cards on light.
  static const white = Color(0xFFFFFFFF);

  // Legacy aliases so existing widgets keep compiling against the 4-colour set.
  static const primary = second;
  static const secondary = prime;
  static const highlight = third;
  static const lifted = prime;

  static const canvasLight = Color(0xFFF5F8F5);
  static const cardLight = white;
  static const fillLight = Color(0xFFE8F0E9);

  static const canvasDark = second;
  static const cardDark = Color(0xFF384C60);
  static const fillDark = Color(0xFF42586D);

  static const inkLight = second;
  static const ink2Light = Color(0xFF4A5D70);
  static const ink3Light = Color(0xFF7C8B99);

  static const inkDark = white;
  static const ink2Dark = Color(0xFFD5E2D8);
  static const ink3Dark = Color(0xFFA9BCC4);

  // Biometric + zone tones, derived from prime → second → third.
  static const sleepDeep = Color(0xFF5A7A93);
  static const sleepLight = prime;
  static const sleepRem = Color(0xFF8FB3C4);
  static const awake = third;

  static const z1 = prime;
  static const z2 = Color(0xFF9CC4A7);
  static const z3 = Color(0xFF6E8CA0);
  static const z4 = Color(0xFFFFD98A);
  static const z5 = third;

  static const goodLight = Color(0xFF4E8C63);
  static const goodDark = prime;
  static const caution = third;

  static const zoneTones = <Color>[z1, z2, z3, z4, z5];
}

/// Semantic surface + ink tokens for one brightness. Attached to [ThemeData]
/// as a [ThemeExtension] so widgets read meaning, never raw hex.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  final Brightness brightness;
  final Color canvas;
  final Color card;
  final Color cardBorder;
  final Color fill;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;

  /// Controls, links, selected icons. Lifted on dark, cobalt on light.
  final Color accent;

  /// Filled calls to action. Cobalt in both modes.
  final Color cta;
  final Color onCta;
  final Color highlight;
  final Color good;

  const AppPalette({
    required this.brightness,
    required this.canvas,
    required this.card,
    required this.cardBorder,
    required this.fill,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.cta,
    required this.onCta,
    required this.highlight,
    required this.good,
  });

  bool get isDark => brightness == Brightness.dark;

  static const light = AppPalette(
    brightness: Brightness.light,
    canvas: Brand.canvasLight,
    card: Brand.cardLight,
    cardBorder: Color(0x1F2E4052), // slate @ 12%
    fill: Brand.fillLight,
    textPrimary: Brand.inkLight,
    textSecondary: Brand.ink2Light,
    textMuted: Brand.ink3Light,
    accent: Brand.second,
    cta: Brand.second,
    onCta: Brand.white,
    highlight: Brand.third,
    good: Brand.goodLight,
  );

  static const dark = AppPalette(
    brightness: Brightness.dark,
    canvas: Brand.canvasDark,
    card: Brand.cardDark,
    cardBorder: Color(0x33BDD9BF), // prime @ 20%
    fill: Brand.fillDark,
    textPrimary: Brand.inkDark,
    textSecondary: Brand.ink2Dark,
    textMuted: Brand.ink3Dark,
    accent: Brand.prime,
    cta: Brand.prime,
    onCta: Brand.second,
    highlight: Brand.third,
    good: Brand.prime,
  );

  static AppPalette of(BuildContext context) =>
      Theme.of(context).extension<AppPalette>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  @override
  AppPalette copyWith({
    Color? canvas,
    Color? card,
    Color? cardBorder,
    Color? fill,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? accent,
    Color? cta,
    Color? onCta,
    Color? highlight,
    Color? good,
  }) {
    return AppPalette(
      brightness: brightness,
      canvas: canvas ?? this.canvas,
      card: card ?? this.card,
      cardBorder: cardBorder ?? this.cardBorder,
      fill: fill ?? this.fill,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      accent: accent ?? this.accent,
      cta: cta ?? this.cta,
      onCta: onCta ?? this.onCta,
      highlight: highlight ?? this.highlight,
      good: good ?? this.good,
    );
  }

  @override
  AppPalette lerp(AppPalette? other, double t) {
    if (other == null) return this;
    return AppPalette(
      brightness: t < 0.5 ? brightness : other.brightness,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      card: Color.lerp(card, other.card, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      fill: Color.lerp(fill, other.fill, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      cta: Color.lerp(cta, other.cta, t)!,
      onCta: Color.lerp(onCta, other.onCta, t)!,
      highlight: Color.lerp(highlight, other.highlight, t)!,
      good: Color.lerp(good, other.good, t)!,
    );
  }
}

extension PaletteContext on BuildContext {
  AppPalette get palette => AppPalette.of(this);
}
