import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'tokens.dart';

/// Material 3 theme of QURYLYS: white blocks on a light grey page, deep green
/// for primary actions, gold only as a small accent. Flat: hairlines instead of
/// shadows, small radii.
abstract final class AppTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(seedColor: Brand.c700, brightness: Brightness.light).copyWith(
      primary: Brand.c800,
      onPrimary: Colors.white,
      primaryContainer: Brand.c100,
      onPrimaryContainer: Brand.c950,
      secondary: Brand.c600,
      secondaryContainer: Brand.c50,
      onSecondaryContainer: Brand.c900,
      tertiary: Gold.goldInk,
      tertiaryContainer: Gold.c100,
      onTertiaryContainer: const Color(0xFF4A3205),
      surface: Colors.white,
      onSurface: Neutral.c900,
      onSurfaceVariant: Neutral.c600,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Surfaces.page,
      surfaceContainer: Surfaces.field,
      surfaceContainerHigh: Neutral.c100,
      surfaceContainerHighest: Neutral.c200,
      outline: Neutral.c300,
      outlineVariant: Surfaces.line,
      error: Danger.ink,
      errorContainer: Danger.bg,
    );

    const base = TextTheme(
      displaySmall: TextStyle(fontSize: 30, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -0.5),
      headlineMedium: TextStyle(fontSize: 24, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.3),
      headlineSmall: TextStyle(fontSize: 21, height: 1.25, fontWeight: FontWeight.w700, letterSpacing: -0.2),
      titleLarge: TextStyle(fontSize: 18, height: 1.3, fontWeight: FontWeight.w700),
      titleMedium: TextStyle(fontSize: 16, height: 1.35, fontWeight: FontWeight.w600),
      titleSmall: TextStyle(fontSize: 14, height: 1.35, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(fontSize: 16, height: 1.45),
      bodyMedium: TextStyle(fontSize: 14, height: 1.45),
      bodySmall: TextStyle(fontSize: 12.5, height: 1.4),
      labelLarge: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 0.1),
      labelMedium: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      labelSmall: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.2),
    );
    final text = base.apply(bodyColor: Neutral.c900, displayColor: Neutral.c900);

    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md));
    const buttonPadding = EdgeInsets.symmetric(horizontal: 20, vertical: 12);
    const buttonSize = Size(64, minTap);
    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(Radii.md),
      borderSide: BorderSide(color: c, width: w),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      textTheme: text,
      scaffoldBackgroundColor: Surfaces.page,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashFactory: InkSparkle.splashFactory,
      // Short, calm transitions; Android's predictive back where available.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        foregroundColor: Neutral.c900,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: Space.page,
        shape: const Border(bottom: BorderSide(color: Surfaces.line)),
        titleTextStyle: text.titleLarge?.copyWith(color: Neutral.c900),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: buttonSize,
          padding: buttonPadding,
          shape: shape,
          textStyle: text.labelLarge,
          disabledBackgroundColor: Neutral.c100,
          disabledForegroundColor: Neutral.c500,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: buttonSize,
          padding: buttonPadding,
          shape: shape,
          foregroundColor: Brand.c800,
          side: const BorderSide(color: Neutral.c200),
          textStyle: text.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, minTap),
          foregroundColor: Brand.c700,
          textStyle: text.labelLarge,
          shape: shape,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(minTap, minTap))),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: Brand.c800,
        foregroundColor: Colors.white,
        elevation: 1,
        highlightElevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Surfaces.field,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: border(Colors.transparent),
        enabledBorder: border(Colors.transparent),
        focusedBorder: border(Brand.c600, 1.5),
        errorBorder: border(Danger.ink),
        focusedErrorBorder: border(Danger.ink, 1.5),
        hintStyle: text.bodyLarge?.copyWith(color: Neutral.c500),
        labelStyle: text.bodyLarge?.copyWith(color: Neutral.c600),
        helperStyle: text.bodySmall?.copyWith(color: Neutral.c500),
        errorMaxLines: 3,
        helperMaxLines: 3,
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
        side: const BorderSide(color: Surfaces.line),
        backgroundColor: Colors.white,
        labelStyle: text.labelMedium?.copyWith(color: Neutral.c800),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        selectedColor: Brand.c100,
        checkmarkColor: Brand.c800,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          minimumSize: const Size(0, minTap),
          selectedBackgroundColor: Brand.c100,
          selectedForegroundColor: Brand.c900,
          side: const BorderSide(color: Neutral.c200),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        indicatorColor: Brand.c100,
        indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
        elevation: 0,
        height: 64,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => text.labelSmall?.copyWith(
            color: s.contains(WidgetState.selected) ? Brand.c900 : Neutral.c600,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w600,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(size: 24, color: s.contains(WidgetState.selected) ? Brand.c800 : Neutral.c600),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: Neutral.c300,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.lg + 4))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg + 4)),
      ),
      listTileTheme: const ListTileThemeData(
        minVerticalPadding: 12,
        minTileHeight: 56,
        contentPadding: EdgeInsets.symmetric(horizontal: Space.lg),
        iconColor: Brand.c700,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : null),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Brand.c700 : null),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: Brand.c700),
      dividerTheme: const DividerThemeData(color: Surfaces.line, space: 1, thickness: 1),
      badgeTheme: const BadgeThemeData(backgroundColor: Brand.c800, textColor: Colors.white),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Neutral.c900,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
      ),
    );
  }
}
