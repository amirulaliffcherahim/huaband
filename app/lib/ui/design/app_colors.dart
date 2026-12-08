import 'package:flutter/material.dart';

/// Brand tokens — "Coastal Pulse" 2-tier system:
///   Tier 1 (UI Chrome): Obsidian/Mist canvas, Card surface, Seafoam/Pine Teal, Ink.
///   Tier 2 (Semantic Data): Sky/Cobalt (Pace/CTL), Coral (HR/ATL), Amber (Warn/Heat),
///   Teal/Emerald (Good/Easy), Steel (Elevation).
class Brand {
  // Core Coastal Pulse hues
  static const tealDark = Color(0xFF2DD4BF);  // Coastal Teal (dark primary)
  static const tealLight = Color(0xFF0B6E5B); // Deep Pine Teal (light primary)
  static const coralDark = Color(0xFFFB7185); // Soft Coral (dark fatigue/HR)
  static const coralLight = Color(0xFFD1492B);// Terracotta Coral (light kinetic)
  static const goldDark = Color(0xFFF5B841);  // Warm Amber (dark warn/PR)
  static const amberLight = Color(0xFFB45309);// Burnt Amber (light warn/PR)
  static const skyDark = Color(0xFF5BA4F5);   // Sky Blue (dark pace/CTL)
  static const cobaltLight = Color(0xFF2563EB);// Cobalt Blue (light pace/CTL)
  static const redDark = Color(0xFFF06A6A);   // Soft Red (dark danger)
  static const redLight = Color(0xFFDC2626);  // Crimson (light danger)
  static const restZone = Color(0xFF64748B);  // Cool Slate (Rest <Z1 HR)

  // Legacy aliases kept for existing widget references
  static const primary = tealLight;
  static const secondary = tealDark;
  static const highlight = goldDark;
  static const lifted = tealDark;

  static const canvasLight = Color(0xFFF4F7F8);
  static const cardLight = Color(0xFFFFFFFF);
  static const fillLight = Color(0xFFEBF0F3);

  static const canvasDark = Color(0xFF080C10);
  static const cardDark = Color(0xFF111820);
  static const fillDark = Color(0xFF17212C);

  static const inkLight = Color(0xFF111A24);
  static const ink2Light = Color(0xFF4B5E70);
  static const ink3Light = Color(0xFF7A8C9E);

  static const inkDark = Color(0xFFEAF0F6);
  static const ink2Dark = Color(0xFF9FB0C2);
  static const ink3Dark = Color(0xFF6E8091);

  // Biometric + zone tones
  static const sleepDeep = Color(0xFF3A7CA5);
  static const sleepLight = tealDark;
  static const sleepRem = Color(0xFF7C8CE0);
  static const awake = goldDark;

  static const z1 = tealDark;
  static const z2 = skyDark;
  static const z3 = Color(0xFF7C8CE0);
  static const z4 = goldDark;
  static const z5 = coralDark;

  static const goodLight = tealLight;
  static const goodDark = tealDark;
  static const caution = goldDark;

  static const zoneTones = <Color>[z1, z2, z3, z4, z5];
}

/// Semantic surface + ink + chart tokens for one brightness.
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
  final Color accent;
  final Color cta;
  final Color onCta;
  final Color highlight;
  final Color good;

  // Tier-2 semantic chart & risk tokens
  final Color chartPace;
  final Color chartHr;
  final Color chartWarn;
  final Color chartGood;
  final Color chartElev;
  final Color danger;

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
    required this.chartPace,
    required this.chartHr,
    required this.chartWarn,
    required this.chartGood,
    required this.chartElev,
    required this.danger,
  });

  bool get isDark => brightness == Brightness.dark;

  static const light = AppPalette(
    brightness: Brightness.light,
    canvas: Brand.canvasLight,
    card: Brand.cardLight,
    cardBorder: Color(0x14102030), // #102030 @ 8%
    fill: Brand.fillLight,
    textPrimary: Brand.inkLight,
    textSecondary: Brand.ink2Light,
    textMuted: Brand.ink3Light,
    accent: Brand.tealLight,
    cta: Brand.tealLight,
    onCta: Color(0xFFFFFFFF),
    highlight: Brand.amberLight,
    good: Brand.goodLight,
    chartPace: Brand.cobaltLight,
    chartHr: Brand.coralLight,
    chartWarn: Brand.amberLight,
    chartGood: Brand.tealLight,
    chartElev: Color(0xFF94A3B8),
    danger: Brand.redLight,
  );

  static const dark = AppPalette(
    brightness: Brightness.dark,
    canvas: Brand.canvasDark,
    card: Brand.cardDark,
    cardBorder: Color(0x12FFFFFF), // #FFFFFF @ 7%
    fill: Brand.fillDark,
    textPrimary: Brand.inkDark,
    textSecondary: Brand.ink2Dark,
    textMuted: Brand.ink3Dark,
    accent: Brand.tealDark,
    cta: Brand.tealDark,
    onCta: Color(0xFF071F19),
    highlight: Brand.goldDark,
    good: Brand.goodDark,
    chartPace: Brand.skyDark,
    chartHr: Brand.coralDark,
    chartWarn: Brand.goldDark,
    chartGood: Brand.tealDark,
    chartElev: Color(0xFF64788A),
    danger: Brand.redDark,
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
    Color? chartPace,
    Color? chartHr,
    Color? chartWarn,
    Color? chartGood,
    Color? chartElev,
    Color? danger,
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
      chartPace: chartPace ?? this.chartPace,
      chartHr: chartHr ?? this.chartHr,
      chartWarn: chartWarn ?? this.chartWarn,
      chartGood: chartGood ?? this.chartGood,
      chartElev: chartElev ?? this.chartElev,
      danger: danger ?? this.danger,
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
      chartPace: Color.lerp(chartPace, other.chartPace, t)!,
      chartHr: Color.lerp(chartHr, other.chartHr, t)!,
      chartWarn: Color.lerp(chartWarn, other.chartWarn, t)!,
      chartGood: Color.lerp(chartGood, other.chartGood, t)!,
      chartElev: Color.lerp(chartElev, other.chartElev, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
    );
  }
}

extension PaletteContext on BuildContext {
  AppPalette get palette => AppPalette.of(this);
}
