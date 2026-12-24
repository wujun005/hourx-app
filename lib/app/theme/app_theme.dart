import 'package:flutter/material.dart';

abstract final class AppColors {
  static const ink = Color(0xFF06182F);
  static const paper = Color(0xFFFFFFFF);
  static const surface = Color(0xFFFBFAF8);
  static const canvas = Color(0xFFF7F6F3);
  static const line = Color(0xFFE8E4DD);
  static const sand = Color(0xFFB89A72);
  static const sandInk = Color(0xFF8A7350);
  static const sandSoft = Color(0xFFF1EEE8);
  // Existing selection widgets share the H5 accent without changing their API.
  static const mint = sandInk;
  static const mintInk = sandInk;
  static const mintSoft = sandSoft;
  static const brass = sand;
  static const brassSoft = sandSoft;
  static const mist = Color(0xFF666B73);
  static const danger = Color(0xFF8C3A3A);
  static const success = Color(0xFF138B77);
  static const successSoft = Color(0xFFE8F5EF);
  static const heroMuted = Color(0xFFC9C5BE);
}

abstract final class AppText {
  static const _sans = 'Inter';
  static const _heading = 'Manrope';
  static const _fallback = [
    'Noto Sans Arabic',
    'PingFang SC',
    'Noto Sans SC',
    'Heiti SC',
  ];

  static const display = TextStyle(
    fontFamily: _heading,
    fontFamilyFallback: _fallback,
    fontWeight: FontWeight.w600,
    fontSize: 32,
    height: 1.18,
    letterSpacing: -0.8,
    color: AppColors.ink,
  );

  static const pageTitle = TextStyle(
    fontFamily: _heading,
    fontFamilyFallback: _fallback,
    fontWeight: FontWeight.w800,
    fontSize: 22,
    height: 1.25,
    letterSpacing: -0.4,
    color: AppColors.ink,
  );

  static const title = TextStyle(
    fontFamily: _heading,
    fontFamilyFallback: _fallback,
    fontWeight: FontWeight.w700,
    fontSize: 20,
    height: 1.3,
    letterSpacing: -0.3,
    color: AppColors.ink,
  );

  static const price = TextStyle(
    fontFamily: _sans,
    fontFamilyFallback: _fallback,
    fontWeight: FontWeight.w800,
    fontSize: 22,
    height: 1.15,
    letterSpacing: -0.5,
    color: AppColors.ink,
  );

  static const body = TextStyle(
    fontFamily: _sans,
    fontFamilyFallback: _fallback,
    fontWeight: FontWeight.w400,
    fontSize: 14,
    height: 1.5,
    letterSpacing: 0,
    color: AppColors.mist,
  );

  static const label = TextStyle(
    fontFamily: _sans,
    fontFamilyFallback: _fallback,
    fontWeight: FontWeight.w600,
    fontSize: 13,
    height: 1.35,
    letterSpacing: 0,
    color: AppColors.ink,
  );

  static const screen = TextStyle(
    fontFamily: _heading,
    fontFamilyFallback: _fallback,
    fontWeight: FontWeight.w700,
    fontSize: 28,
    height: 1.2,
    letterSpacing: -0.6,
    color: AppColors.ink,
  );

  static const button = TextStyle(
    fontFamily: _sans,
    fontFamilyFallback: _fallback,
    fontWeight: FontWeight.w700,
    fontSize: 16,
    height: 1.25,
    letterSpacing: 0,
  );

  static const eyebrow = TextStyle(
    fontFamily: _sans,
    fontFamilyFallback: _fallback,
    fontWeight: FontWeight.w700,
    fontSize: 12,
    height: 1.2,
    letterSpacing: 0.6,
    color: AppColors.mintInk,
  );
}

abstract final class AppTheme {
  static ThemeData get light {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: AppColors.ink,
          brightness: Brightness.light,
        ).copyWith(
          primary: AppColors.ink,
          onPrimary: Colors.white,
          secondary: AppColors.sandInk,
          onSecondary: Colors.white,
          surface: AppColors.paper,
          onSurface: AppColors.ink,
          error: AppColors.danger,
          onError: Colors.white,
        );

    const radius = BorderRadius.all(Radius.circular(16));
    const border = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: AppColors.line),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.canvas,
      splashColor: const Color(0x1405152B),
      highlightColor: const Color(0x0A05152B),
      dividerColor: AppColors.line,
      dividerTheme: const DividerThemeData(
        color: AppColors.line,
        thickness: 1,
        space: 1,
      ),
      fontFamily: AppText._sans,
      fontFamilyFallback: AppText._fallback,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      cardTheme: const CardThemeData(
        color: AppColors.paper,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          side: BorderSide(color: AppColors.line),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.paper,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: AppColors.line,
        showDragHandle: false,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: AppColors.paper,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: AppText.title,
        insetPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        actionsPadding: EdgeInsets.fromLTRB(24, 0, 24, 20),
        constraints: BoxConstraints(minWidth: 280, maxWidth: 480),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(24)),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.paper,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        foregroundColor: AppColors.ink,
        titleTextStyle: AppText.pageTitle,
        iconTheme: IconThemeData(color: AppColors.ink),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.ink,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.paper,
        selectedColor: AppColors.sandSoft,
        checkmarkColor: AppColors.sandInk,
        labelStyle: AppText.label,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        side: const BorderSide(color: AppColors.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: AppColors.ink,
        selectionColor: AppColors.mintSoft,
        selectionHandleColor: AppColors.ink,
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.ink,
        contentTextStyle: TextStyle(
          fontFamily: AppText._sans,
          color: Colors.white,
          fontSize: 14,
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        hintStyle: TextStyle(color: AppColors.mist, fontFamily: AppText._sans),
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: border,
        enabledBorder: border,
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: AppColors.mint, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: AppColors.danger),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          shadowColor: Colors.transparent,
          backgroundColor: AppColors.ink,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          disabledBackgroundColor: AppColors.line,
          disabledForegroundColor: AppColors.mist,
          shape: const RoundedRectangleBorder(borderRadius: radius),
          textStyle: AppText.button,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.ink,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: const RoundedRectangleBorder(borderRadius: radius),
          textStyle: AppText.button,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.ink,
          minimumSize: const Size(48, 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          side: const BorderSide(color: AppColors.line),
          shape: const RoundedRectangleBorder(borderRadius: radius),
          textStyle: AppText.button,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.ink,
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: const RoundedRectangleBorder(borderRadius: radius),
          textStyle: AppText.button,
        ),
      ),
    );
  }
}
