import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_colors.dart';
import 'app_typography.dart';

/// Single source of truth for both themes. Surfaces are tonal, borders are
/// hairlines, and every control that carries state uses the brand accent.
class AppTheme {
  static const seed = Brand.primary;

  static ThemeData light() => _build(AppPalette.light);
  static ThemeData dark() => _build(AppPalette.dark);

  /// Status bar icons must contrast with the canvas, not with the app bar:
  /// light glyphs on the dark canvas, dark glyphs on the light canvas.
  static SystemUiOverlayStyle overlayStyle(AppPalette p) {
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: p.isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: p.isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: p.canvas,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          p.isDark ? Brightness.light : Brightness.dark,
    );
  }

  static ThemeData _build(AppPalette p) {
    final scheme = ColorScheme(
      brightness: p.brightness,
      primary: p.accent,
      onPrimary: Colors.white,
      primaryContainer: p.isDark
          ? Brand.primary.withValues(alpha: 0.35)
          : Brand.secondary.withValues(alpha: 0.32),
      onPrimaryContainer: p.isDark ? Brand.inkDark : Brand.primary,
      secondary: Brand.secondary,
      onSecondary: p.isDark ? Brand.canvasDark : Brand.primary,
      secondaryContainer: p.fill,
      onSecondaryContainer: p.textPrimary,
      tertiary: Brand.highlight,
      onTertiary: Colors.white,
      error: const Color(0xFFD9534F),
      onError: Colors.white,
      surface: p.card,
      onSurface: p.textPrimary,
      surfaceContainerHighest: p.fill,
      onSurfaceVariant: p.textSecondary,
      outline: p.cardBorder,
      outlineVariant: p.isDark ? const Color(0x14A4B0F5) : const Color(0x14282F3D),
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: p.isDark ? Brand.cardLight : Brand.canvasDark,
      onInverseSurface: p.isDark ? Brand.inkLight : Brand.inkDark,
    );

    final text = TextTheme(
      displayLarge: AppType.hero(p.textPrimary),
      displayMedium: AppType.hero(p.textPrimary, size: 34),
      displaySmall: AppType.hero(p.textPrimary, size: 30, weight: 760),
      headlineMedium: AppType.screenTitle(p.textPrimary),
      headlineSmall: AppType.sectionHeader(p.textPrimary),
      titleLarge: AppType.cardTitle(p.textPrimary),
      titleMedium: AppType.rowTitle(p.textPrimary),
      titleSmall: AppType.label(p.textSecondary),
      bodyLarge: AppType.body(p.textPrimary, size: 15),
      bodyMedium: AppType.body(p.textPrimary),
      bodySmall: AppType.caption(p.textSecondary),
      labelLarge: AppType.label(p.textPrimary, size: 13),
      labelMedium: AppType.caption(p.textSecondary),
      labelSmall: AppType.caption(p.textMuted, size: 11.5),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: p.brightness,
      colorScheme: scheme,
      fontFamily: 'Nunito',
      textTheme: text,
      extensions: <ThemeExtension<dynamic>>[p],
      scaffoldBackgroundColor: p.canvas,
      canvasColor: p.canvas,
      splashFactory: InkSparkle.splashFactory,
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: p.canvas,
        surfaceTintColor: Colors.transparent,
        foregroundColor: p.textPrimary,
        systemOverlayStyle: overlayStyle(p),
        titleTextStyle: AppType.screenTitle(p.textPrimary),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: p.card,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: p.cardBorder),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        titleTextStyle: AppType.cardTitle(p.textPrimary),
        contentTextStyle: AppType.body(p.textSecondary),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalBarrierColor: Colors.transparent,
      ),
      dividerTheme: DividerThemeData(
        color: p.isDark ? const Color(0x14A4B0F5) : const Color(0x0F141824),
        thickness: 1,
        space: 1,
      ),
      iconTheme: IconThemeData(color: p.textSecondary, size: 20),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.fill,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        labelStyle: AppType.caption(p.textSecondary),
        hintStyle: AppType.caption(p.textMuted),
        helperStyle: AppType.caption(p.textMuted, size: 11.5),
        errorStyle: AppType.caption(scheme.error, size: 12),
        floatingLabelStyle: AppType.caption(p.accent),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: p.accent.withValues(alpha: 0.55), width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.error.withValues(alpha: 0.6)),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.error),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.cta,
          foregroundColor: p.onCta,
          disabledBackgroundColor: p.fill,
          disabledForegroundColor: p.textMuted,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 22),
          textStyle: AppType.label(p.onCta, size: 15),
          shape: const StadiumBorder(),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.textPrimary,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          side: BorderSide(color: p.cardBorder),
          textStyle: AppType.label(p.textPrimary, size: 15),
          shape: const StadiumBorder(),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.accent,
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          textStyle: AppType.label(p.accent, size: 14),
          shape: const StadiumBorder(),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: Brand.primary,
        inactiveTrackColor: Brand.secondary.withValues(alpha: p.isDark ? 0.28 : 0.55),
        thumbColor: Brand.primary,
        overlayColor: Brand.primary.withValues(alpha: 0.12),
        valueIndicatorColor: Brand.primary,
        valueIndicatorTextStyle: AppType.numeric(Colors.white, size: 13),
        trackHeight: 5,
        tickMarkShape: SliderTickMarkShape.noTickMark,
        trackShape: const RoundedRectSliderTrackShape(),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : p.card,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.accent : p.fill,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? Colors.transparent
              : p.cardBorder,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.isDark ? p.card : Brand.inkLight,
        contentTextStyle: AppType.body(p.isDark ? p.textPrimary : Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.accent,
        linearMinHeight: 3,
        linearTrackColor: p.fill,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: p.textSecondary,
        textColor: p.textPrimary,
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 2),
        titleTextStyle: AppType.rowTitle(p.textPrimary),
        subtitleTextStyle: AppType.caption(p.textSecondary),
        minVerticalPadding: 10,
      ),
      expansionTileTheme: ExpansionTileThemeData(
        iconColor: p.textMuted,
        collapsedIconColor: p.textMuted,
        textColor: p.textPrimary,
        collapsedTextColor: p.textPrimary,
        shape: const Border(),
        collapsedShape: const Border(),
        childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.accent : Colors.transparent,
        ),
        side: BorderSide(color: p.textMuted, width: 1.4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: AppType.body(p.textPrimary),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: p.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: p.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        headerBackgroundColor: Brand.primary,
        headerForegroundColor: Colors.white,
      ),
    );
  }
}
