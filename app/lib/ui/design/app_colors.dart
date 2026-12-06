import 'package:flutter/material.dart';

/// Brand tokens. One cobalt, one periwinkle, one warm amber. Nothing else is
/// allowed to carry meaning, except the biometric tones below, which are
/// derived from the same three hues so charts stay in family.
class Brand {
  static const primary = Color(0xFF4464AD);
  static const secondary = Color(0xFFA4B0F5);
  static const highlight = Color(0xFFF58F29);

  /// Slightly lifted cobalt for interactive marks on dark surfaces.
  static const lifted = Color(0xFF6282E3);

  static const canvasLight = Color(0xFFF6F7FB);
  static const cardLight = Color(0xFFFFFFFF);
  static const fillLight = Color(0xFFEEF1FA);

  static const canvasDark = Color(0xFF0D1017);
  static const cardDark = Color(0xFF151A25);
  static const fillDark = Color(0xFF1D2434);

  static const inkLight = Color(0xFF141824);
  static const ink2Light = Color(0xFF5B6478);
  static const ink3Light = Color(0xFF8C95A8);

  static const inkDark = Color(0xFFF2F4FA);
  static const ink2Dark = Color(0xFFA1AAC0);
  static const ink3Dark = Color(0xFF69738A);

  // Biometric + zone tones.
  static const sleepDeep = Color(0xFF4464AD);
  static const sleepLight = Color(0xFFA4B0F5);
  static const sleepRem = Color(0xFF7E6BC4);
  static const awake = highlight;

  static const z1 = Color(0xFF9BA9E8);
  static const z2 = Color(0xFF6B85D6);
  static const z3 = Color(0xFF4464AD);
  static const z4 = Color(0xFFE89B48);
  static const z5 = Color(0xFFF58F29);

  static const goodLight = Color(0xFF38A169);
  static const goodDark = Color(0xFF52C488);
  static const caution = highlight;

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
    cardBorder: Color(0x144464AD), // primary @ 8%
    fill: Brand.fillLight,
    textPrimary: Brand.inkLight,
    textSecondary: Brand.ink2Light,
    textMuted: Brand.ink3Light,
    accent: Brand.primary,
    cta: Brand.primary,
    onCta: Colors.white,
    highlight: Brand.highlight,
    good: Brand.goodLight,
  );

  static const dark = AppPalette(
    brightness: Brightness.dark,
    canvas: Brand.canvasDark,
    card: Brand.cardDark,
    cardBorder: Color(0x1AA4B0F5), // secondary @ 10%
    fill: Brand.fillDark,
    textPrimary: Brand.inkDark,
    textSecondary: Brand.ink2Dark,
    textMuted: Brand.ink3Dark,
    accent: Brand.lifted,
    cta: Brand.primary,
    onCta: Colors.white,
    highlight: Brand.highlight,
    good: Brand.goodDark,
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
