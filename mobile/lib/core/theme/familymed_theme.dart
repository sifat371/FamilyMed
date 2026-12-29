import 'package:flutter/material.dart';

/// Every text colour keeps a contrast of at least 4.5 on white and on its own
/// soft background.
abstract final class FamilyMedColors {
  static const appBackground = Colors.white;
  static const surface = Colors.white;
  static const primary = Color(0xFF0F6A60);
  static const primarySoft = Color(0xFFEEF4F2);
  static const textPrimary = Color(0xFF0F2B2A);
  static const textSecondary = Color(0xFF526765);
  static const border = Color(0xFFE2EAE7);
  static const success = Color(0xFF0F6A60);
  static const successSoft = Color(0xFFE4F1EC);
  static const warning = Color(0xFFA03D1D);
  static const warningSoft = Color(0xFFFFF1EA);

  /// The one action that matters now. Always with [onAction] on top.
  static const action = Color(0xFFFF7A4F);
  static const onAction = Color(0xFF2A0D02);

  /// A quieter button on the green.
  static const primaryDeep = Color(0xFF0A4F47);

  /// For shapes only: too light for text.
  static const coral = Color(0xFFFF8A66);
}

abstract final class FamilyMedTheme {
  static const _radius = 14.0;
  static const _font = 'AnekBangla';

  static ThemeData get light {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: FamilyMedColors.primary,
          brightness: Brightness.light,
          surface: FamilyMedColors.surface,
        ).copyWith(
          primary: FamilyMedColors.primary,
          onPrimary: Colors.white,
          secondary: FamilyMedColors.primary,
          surface: FamilyMedColors.surface,
          onSurface: FamilyMedColors.textPrimary,
          outline: FamilyMedColors.border,
          outlineVariant: FamilyMedColors.border,
          error: FamilyMedColors.warning,
          errorContainer: FamilyMedColors.warningSoft,
        );

    final base = ThemeData(
      useMaterial3: true,
      fontFamily: _font,
      scaffoldBackgroundColor: FamilyMedColors.appBackground,
      colorScheme: scheme,
    );

    return base.copyWith(
      textTheme: base.textTheme.copyWith(
        headlineLarge: const TextStyle(
          fontFamily: _font,
          fontSize: 32,
          height: 1.15,
          fontWeight: FontWeight.w600,
          color: FamilyMedColors.textPrimary,
        ),
        headlineMedium: const TextStyle(
          fontFamily: _font,
          fontSize: 26,
          height: 1.15,
          fontWeight: FontWeight.w600,
          color: FamilyMedColors.textPrimary,
        ),
        headlineSmall: const TextStyle(
          fontFamily: _font,
          fontSize: 22,
          height: 1.2,
          fontWeight: FontWeight.w600,
          color: FamilyMedColors.textPrimary,
        ),
        titleLarge: const TextStyle(
          fontFamily: _font,
          fontSize: 21,
          height: 1.25,
          fontWeight: FontWeight.w600,
          color: FamilyMedColors.textPrimary,
        ),
        titleMedium: const TextStyle(
          fontFamily: _font,
          fontSize: 18,
          height: 1.25,
          fontWeight: FontWeight.w600,
          color: FamilyMedColors.textPrimary,
        ),
        bodyLarge: const TextStyle(
          fontFamily: _font,
          fontSize: 17,
          height: 1.35,
          color: FamilyMedColors.textPrimary,
        ),
        bodyMedium: const TextStyle(
          fontFamily: _font,
          fontSize: 16,
          height: 1.35,
          color: FamilyMedColors.textPrimary,
        ),
        bodySmall: const TextStyle(
          fontFamily: _font,
          fontSize: 14.5,
          height: 1.35,
          color: FamilyMedColors.textSecondary,
        ),
        labelLarge: const TextStyle(
          fontFamily: _font,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
        labelMedium: const TextStyle(
          fontFamily: _font,
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
          color: FamilyMedColors.textSecondary,
        ),
      ),
      appBarTheme: const AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        // Lines up with the 20 px page margin.
        titleSpacing: 16,
        backgroundColor: FamilyMedColors.appBackground,
        foregroundColor: FamilyMedColors.textPrimary,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          fontFamily: _font,
          fontSize: 22,
          height: 1.25,
          fontWeight: FontWeight.w700,
          color: FamilyMedColors.textPrimary,
        ),
        iconTheme: IconThemeData(color: FamilyMedColors.primary),
      ),
      cardTheme: CardThemeData(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: FamilyMedColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: FamilyMedColors.border),
          borderRadius: BorderRadius.circular(18),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(50),
          backgroundColor: FamilyMedColors.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xFFDFE8E5),
          disabledForegroundColor: FamilyMedColors.textSecondary,
          textStyle: const TextStyle(
            fontFamily: _font,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(_radius),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(50),
          foregroundColor: FamilyMedColors.primary,
          backgroundColor: FamilyMedColors.surface,
          side: const BorderSide(color: FamilyMedColors.border, width: 1.5),
          textStyle: const TextStyle(
            fontFamily: _font,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(_radius),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: FamilyMedColors.primary,
          textStyle: const TextStyle(
            fontFamily: _font,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: FamilyMedColors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 15,
          vertical: 15,
        ),
        labelStyle: const TextStyle(
          fontFamily: _font,
          color: FamilyMedColors.textSecondary,
          fontWeight: FontWeight.w600,
        ),
        hintStyle: const TextStyle(color: FamilyMedColors.textSecondary),
        border: OutlineInputBorder(
          borderSide: const BorderSide(color: FamilyMedColors.border),
          borderRadius: BorderRadius.circular(_radius),
        ),
        enabledBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: FamilyMedColors.border),
          borderRadius: BorderRadius.circular(_radius),
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: const BorderSide(
            color: FamilyMedColors.primary,
            width: 1.5,
          ),
          borderRadius: BorderRadius.circular(_radius),
        ),
        errorBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: FamilyMedColors.warning),
          borderRadius: BorderRadius.circular(_radius),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderSide: const BorderSide(
            color: FamilyMedColors.warning,
            width: 1.5,
          ),
          borderRadius: BorderRadius.circular(_radius),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: FamilyMedColors.primarySoft,
        selectedColor: FamilyMedColors.primarySoft,
        side: BorderSide.none,
        labelStyle: const TextStyle(
          fontFamily: _font,
          color: FamilyMedColors.primary,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 4),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: FamilyMedColors.textPrimary,
        actionTextColor: const Color(0xFFFFBE8A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: FamilyMedColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: FamilyMedColors.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: const Color(0xFFD9EAE5),
        elevation: 3,
        iconTheme: const WidgetStatePropertyAll(
          IconThemeData(color: FamilyMedColors.primary),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: _font,
            fontSize: 14,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: FamilyMedColors.textPrimary,
          ),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: FamilyMedColors.border,
        thickness: 1,
      ),
    );
  }
}
