import 'package:flutter/material.dart';

/// Centralized Shimmer/Skeleton colors driven by theme brightness.
///
/// Dark Mode strictly uses dark gray shades (`Grey 800` base / `Grey 700`
/// highlight) without any light gray patches.
@immutable
class SkeletonTheme extends ThemeExtension<SkeletonTheme> {
  const SkeletonTheme({
    required this.baseColor,
    required this.highlightColor,
  });

  final Color baseColor;
  final Color highlightColor;

  static const light = SkeletonTheme(
    baseColor: Color(0xFFE3E8F0),
    highlightColor: Color(0xFFF4F6FA),
  );

  static final dark = SkeletonTheme(
    baseColor: Colors.grey.shade800,
    highlightColor: Colors.grey.shade700,
  );

  @override
  SkeletonTheme copyWith({Color? baseColor, Color? highlightColor}) {
    return SkeletonTheme(
      baseColor: baseColor ?? this.baseColor,
      highlightColor: highlightColor ?? this.highlightColor,
    );
  }

  @override
  SkeletonTheme lerp(ThemeExtension<SkeletonTheme>? other, double t) {
    if (other is! SkeletonTheme) return this;
    return SkeletonTheme(
      baseColor: Color.lerp(baseColor, other.baseColor, t) ?? baseColor,
      highlightColor:
          Color.lerp(highlightColor, other.highlightColor, t) ?? highlightColor,
    );
  }
}

/// Centralized semantic tokens for cards, borders, ratings, and status badges.
@immutable
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  const AppSemanticColors({
    required this.elevatedSurface,
    required this.subtleBorder,
    required this.mutedText,
    required this.ratingAgain,
    required this.ratingHard,
    required this.ratingGood,
    required this.ratingEasy,
    required this.chartGrid,
  });

  final Color elevatedSurface;
  final Color subtleBorder;
  final Color mutedText;
  final Color ratingAgain;
  final Color ratingHard;
  final Color ratingGood;
  final Color ratingEasy;
  final Color chartGrid;

  static const light = AppSemanticColors(
    elevatedSurface: Color(0xFFF0F4FA),
    subtleBorder: Color(0xFFDCE3EE),
    mutedText: Color(0xFF5A6577),
    ratingAgain: Color(0xFFC62828),
    ratingHard: Color(0xFFD97706),
    ratingGood: Color(0xFF1E5AA8),
    ratingEasy: Color(0xFF15803D),
    chartGrid: Color(0xFFE5EAF2),
  );

  static const dark = AppSemanticColors(
    elevatedSurface: Color(0xFF252831),
    subtleBorder: Color(0xFF323642),
    mutedText: Color(0xFF9EA7B8),
    ratingAgain: Color(0xFFF87171),
    ratingHard: Color(0xFFFBBF24),
    ratingGood: Color(0xFF60A5FA),
    ratingEasy: Color(0xFF4ADE80),
    chartGrid: Color(0xFF2B2F3A),
  );

  @override
  AppSemanticColors copyWith({
    Color? elevatedSurface,
    Color? subtleBorder,
    Color? mutedText,
    Color? ratingAgain,
    Color? ratingHard,
    Color? ratingGood,
    Color? ratingEasy,
    Color? chartGrid,
  }) {
    return AppSemanticColors(
      elevatedSurface: elevatedSurface ?? this.elevatedSurface,
      subtleBorder: subtleBorder ?? this.subtleBorder,
      mutedText: mutedText ?? this.mutedText,
      ratingAgain: ratingAgain ?? this.ratingAgain,
      ratingHard: ratingHard ?? this.ratingHard,
      ratingGood: ratingGood ?? this.ratingGood,
      ratingEasy: ratingEasy ?? this.ratingEasy,
      chartGrid: chartGrid ?? this.chartGrid,
    );
  }

  @override
  AppSemanticColors lerp(ThemeExtension<AppSemanticColors>? other, double t) {
    if (other is! AppSemanticColors) return this;
    return AppSemanticColors(
      elevatedSurface:
          Color.lerp(elevatedSurface, other.elevatedSurface, t) ??
              elevatedSurface,
      subtleBorder:
          Color.lerp(subtleBorder, other.subtleBorder, t) ?? subtleBorder,
      mutedText: Color.lerp(mutedText, other.mutedText, t) ?? mutedText,
      ratingAgain:
          Color.lerp(ratingAgain, other.ratingAgain, t) ?? ratingAgain,
      ratingHard: Color.lerp(ratingHard, other.ratingHard, t) ?? ratingHard,
      ratingGood: Color.lerp(ratingGood, other.ratingGood, t) ?? ratingGood,
      ratingEasy: Color.lerp(ratingEasy, other.ratingEasy, t) ?? ratingEasy,
      chartGrid: Color.lerp(chartGrid, other.chartGrid, t) ?? chartGrid,
    );
  }
}

/// Material 3 Light and Dark theme definitions following WCAG contrast
/// requirements (NFR-12) and clean visual hierarchy (CA-NFR-01).
abstract final class AppTheme {
  static const Color _seedColor = Color(0xFF1E5AA8);
  static const Color _secondaryColor = Color(0xFF0E7C7B);

  static ThemeData light() {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: _seedColor,
      secondary: _secondaryColor,
      brightness: Brightness.light,
    );
    final colorScheme = baseScheme.copyWith(
      surface: const Color(0xFFFFFFFF),
      surfaceContainerLowest: const Color(0xFFFFFFFF),
      surfaceContainerLow: const Color(0xFFF3F6FA),
      surfaceContainer: const Color(0xFFEDF1F7),
      surfaceContainerHigh: const Color(0xFFE5EAF2),
      surfaceContainerHighest: const Color(0xFFDCE3EE),
    );
    return _buildTheme(
      colorScheme: colorScheme,
      scaffoldBg: const Color(0xFFF6F8FB),
      appBarBg: const Color(0xFFFFFFFF),
      cardBg: const Color(0xFFFFFFFF),
      navBg: const Color(0xFFFFFFFF),
      semantics: AppSemanticColors.light,
      skeleton: SkeletonTheme.light,
    );
  }

  static ThemeData dark() {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF4B8DF8),
      secondary: const Color(0xFF2DD4BF),
      brightness: Brightness.dark,
    );
    final colorScheme = baseScheme.copyWith(
      surface: const Color(0xFF1A1C22),
      surfaceContainerLowest: const Color(0xFF121316),
      surfaceContainerLow: const Color(0xFF1E2027),
      surfaceContainer: const Color(0xFF242730),
      surfaceContainerHigh: const Color(0xFF2C303A),
      surfaceContainerHighest: const Color(0xFF343844),
      onSurface: const Color(0xFFECEFF4),
      onSurfaceVariant: const Color(0xFFB4BCCB),
      outline: const Color(0xFF4A505E),
      outlineVariant: const Color(0xFF323642),
    );
    return _buildTheme(
      colorScheme: colorScheme,
      scaffoldBg: const Color(0xFF121316),
      appBarBg: const Color(0xFF181A20),
      cardBg: const Color(0xFF1E2027),
      navBg: const Color(0xFF181A20),
      semantics: AppSemanticColors.dark,
      skeleton: SkeletonTheme.dark,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme colorScheme,
    required Color scaffoldBg,
    required Color appBarBg,
    required Color cardBg,
    required Color navBg,
    required AppSemanticColors semantics,
    required SkeletonTheme skeleton,
  }) {
    final isDark = colorScheme.brightness == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBg,
      extensions: [semantics, skeleton],
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: appBarBg,
        foregroundColor: colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: cardBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: semantics.subtleBorder),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: semantics.subtleBorder),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: semantics.subtleBorder,
        thickness: 1,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: semantics.elevatedSurface,
        selectedColor: colorScheme.primaryContainer,
        side: BorderSide(color: semantics.subtleBorder),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor:
            isDark ? const Color(0xFF242730) : colorScheme.surfaceContainerLow,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: semantics.subtleBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: semantics.subtleBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          side: BorderSide(color: semantics.subtleBorder),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        backgroundColor: navBg,
        surfaceTintColor: Colors.transparent,
        indicatorColor: colorScheme.primaryContainer,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

extension AppThemeContextExtension on BuildContext {
  AppSemanticColors get semanticColors {
    final ext = Theme.of(this).extension<AppSemanticColors>();
    if (ext != null) return ext;
    return Theme.of(this).brightness == Brightness.dark
        ? AppSemanticColors.dark
        : AppSemanticColors.light;
  }

  SkeletonTheme get skeletonTheme {
    final ext = Theme.of(this).extension<SkeletonTheme>();
    if (ext != null) return ext;
    return Theme.of(this).brightness == Brightness.dark
        ? SkeletonTheme.dark
        : SkeletonTheme.light;
  }
}
