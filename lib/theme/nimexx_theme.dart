import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

/// Centralized Obsidian Cinema color tokens for Nimexx (WCAG AA verified).
abstract final class NimexxColors {
  static const Color canvas = Color(0xFF0B0D13);
  static const Color canvasDeep = Color(0xFF080A0F);
  static const Color surface = Color(0xFF131620);
  static const Color surfaceElevated = Color(0xFF1B202E);
  static const Color surfaceHighlight = Color(0xFF23293B);
  static const Color surfaceGlass = Color(0xD9141824);

  static const Color borderSubtle = Color(0x16FFFFFF);
  static const Color borderMedium = Color(0x2BFFFFFF);
  static const Color borderInteractive = Color(0xFF5E6780);

  static const Color accent = Color(0xFFD93829);
  static const Color accentBright = Color(0xFFE54B3C);
  static const Color accentSoft = Color(0x26E54B3C);
  static const Color accentBorder = Color(0x66E54B3C);

  static const Color textPrimary = Color(0xFFF4F5F7);
  static const Color textSecondary = Color(0xFFA6ADBB);
  static const Color textMuted = Color(0xFF8C95A6);

  static const Color success = Color(0xFF34D399);
  static const Color successSoft = Color(0x2234D399);
  static const Color warning = Color(0xFFFBBF24);
  static const Color warningSoft = Color(0x22FBBF24);
  static const Color danger = Color(0xFFF87171);
  static const Color dangerSoft = Color(0x22F87171);
  static const Color info = Color(0xFF60A5FA);
  static const Color infoSoft = Color(0x2260A5FA);

  static const Color shimmerBase = Color(0xFF161A26);
  static const Color shimmerHighlight = Color(0xFF242A3C);

  static const LinearGradient canvasGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF141824), canvas],
    stops: [0.0, 0.35],
  );

  static const LinearGradient heroTopScrim = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x990B0D13), Colors.transparent],
  );

  static const LinearGradient heroBottomScrim = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Colors.transparent,
      Color(0x990B0D13),
      canvas,
    ],
    stops: [0.0, 0.58, 1.0],
  );
}

/// Standardized 4/8dp spacing, radii, and animation timings.
abstract final class NimexxTokens {
  static const double spaceXs = 4;
  static const double spaceSm = 8;
  static const double spaceMd = 12;
  static const double spaceBase = 16;
  static const double spaceLg = 20;
  static const double spaceXl = 24;
  static const double space2xl = 32;

  static const double radiusXs = 6;
  static const double radiusSm = 8;
  static const double radiusMd = 12;
  static const double radiusLg = 16;
  static const double radiusXl = 20;
  static const double radiusPill = 999;

  /// Bottom clearance so scrollable lists never sit behind the floating bar.
  static const double bottomBarClearance = 108;

  static const Duration animFast = Duration(milliseconds: 180);
  static const Duration animNormal = Duration(milliseconds: 260);
  static const Duration animSlow = Duration(milliseconds: 340);

  static const Curve curveStandard = Curves.easeOutCubic;
  static const Curve curveEmphasized = Curves.easeInOutCubicEmphasized;

  static const List<BoxShadow> ambientShadow = [
    BoxShadow(
      color: Color(0x52000000),
      blurRadius: 18,
      offset: Offset(0, 8),
    ),
  ];

  static const SystemUiOverlayStyle systemOverlayStyle = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: NimexxColors.canvas,
    systemNavigationBarIconBrightness: Brightness.light,
  );
}

/// Consistent display (`Outfit`) and body (`Plus Jakarta Sans`) styles.
abstract final class NimexxTypography {
  static TextStyle displayLarge({Color color = NimexxColors.textPrimary}) =>
      GoogleFonts.outfit(
        fontSize: 28,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
        height: 1.15,
        color: color,
      );

  static TextStyle headline({Color color = NimexxColors.textPrimary}) =>
      GoogleFonts.outfit(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        height: 1.2,
        color: color,
      );

  static TextStyle title({Color color = NimexxColors.textPrimary}) =>
      GoogleFonts.outfit(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.1,
        height: 1.25,
        color: color,
      );

  static TextStyle sectionTitle({
    double fontSize = 19,
    Color color = NimexxColors.textPrimary,
  }) =>
      GoogleFonts.oswald(
        fontSize: fontSize,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.2,
        height: 1.15,
        color: color,
      );

  static TextStyle subtitle({Color color = NimexxColors.textPrimary}) =>
      GoogleFonts.plusJakartaSans(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: color,
      );

  static TextStyle body({Color color = NimexxColors.textSecondary}) =>
      GoogleFonts.plusJakartaSans(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: color,
      );

  static TextStyle label({Color color = NimexxColors.textPrimary}) =>
      GoogleFonts.plusJakartaSans(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        height: 1.25,
        color: color,
      );

  static TextStyle caption({Color color = NimexxColors.textMuted}) =>
      GoogleFonts.plusJakartaSans(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        height: 1.3,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static TextStyle numeric({
    double fontSize = 13,
    FontWeight fontWeight = FontWeight.w700,
    Color color = NimexxColors.textPrimary,
  }) =>
      GoogleFonts.plusJakartaSans(
        fontSize: fontSize,
        fontWeight: fontWeight,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
}

/// Smooth fade + short vertical slide transition (260ms) across routes.
class NimexxPageTransitionsBuilder extends PageTransitionsBuilder {
  const NimexxPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return child;
    }

    final curved = CurvedAnimation(
      parent: animation,
      curve: NimexxTokens.curveStandard,
      reverseCurve: Curves.easeInCubic,
    );

    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.025),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

/// Builds the Material 3 Obsidian Cinema theme for Nimexx.
ThemeData buildNimexxDarkTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  final baseTextTheme = GoogleFonts.plusJakartaSansTextTheme(base.textTheme).apply(
    bodyColor: NimexxColors.textPrimary,
    displayColor: NimexxColors.textPrimary,
  );

  const colorScheme = ColorScheme.dark(
    primary: NimexxColors.accent,
    onPrimary: Colors.white,
    primaryContainer: NimexxColors.accentSoft,
    onPrimaryContainer: NimexxColors.textPrimary,
    secondary: NimexxColors.accentBright,
    onSecondary: Colors.white,
    surface: NimexxColors.surface,
    onSurface: NimexxColors.textPrimary,
    surfaceContainerHighest: NimexxColors.surfaceElevated,
    onSurfaceVariant: NimexxColors.textSecondary,
    error: NimexxColors.danger,
    onError: NimexxColors.canvas,
    outline: NimexxColors.borderInteractive,
    outlineVariant: NimexxColors.borderSubtle,
  );

  return base.copyWith(
    colorScheme: colorScheme,
    scaffoldBackgroundColor: NimexxColors.canvas,
    canvasColor: NimexxColors.canvas,
    textTheme: baseTextTheme,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: NimexxPageTransitionsBuilder(),
        TargetPlatform.iOS: NimexxPageTransitionsBuilder(),
        TargetPlatform.windows: NimexxPageTransitionsBuilder(),
        TargetPlatform.linux: NimexxPageTransitionsBuilder(),
        TargetPlatform.macOS: NimexxPageTransitionsBuilder(),
      },
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: NimexxColors.canvas,
      surfaceTintColor: Colors.transparent,
      foregroundColor: NimexxColors.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      systemOverlayStyle: NimexxTokens.systemOverlayStyle,
      titleTextStyle: NimexxTypography.title(),
      iconTheme: const IconThemeData(color: NimexxColors.textPrimary, size: 22),
    ),
    cardTheme: CardThemeData(
      color: NimexxColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
        side: const BorderSide(color: NimexxColors.borderSubtle),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: NimexxColors.borderSubtle,
      thickness: 1,
      space: 1,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: NimexxColors.accent,
        foregroundColor: Colors.white,
        disabledBackgroundColor: NimexxColors.surfaceElevated,
        disabledForegroundColor: NimexxColors.textMuted,
        elevation: 0,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        textStyle: NimexxTypography.label(color: Colors.white),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NimexxTokens.radiusPill),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: NimexxColors.textPrimary,
        side: const BorderSide(color: NimexxColors.borderMedium),
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        textStyle: NimexxTypography.label(),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NimexxTokens.radiusPill),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: NimexxColors.accentBright,
        minimumSize: const Size(44, 44),
        textStyle: NimexxTypography.label(color: NimexxColors.accentBright),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: NimexxColors.surfaceElevated,
      hintStyle: NimexxTypography.body(color: NimexxColors.textMuted),
      labelStyle: NimexxTypography.body(color: NimexxColors.textSecondary),
      prefixIconColor: NimexxColors.textMuted,
      suffixIconColor: NimexxColors.textMuted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
        borderSide: const BorderSide(color: NimexxColors.borderSubtle),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
        borderSide: const BorderSide(color: NimexxColors.borderSubtle),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
        borderSide: const BorderSide(color: NimexxColors.accentBright, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
        borderSide: const BorderSide(color: NimexxColors.danger),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: NimexxColors.surface,
      selectedColor: NimexxColors.accentSoft,
      labelStyle: NimexxTypography.label(),
      side: const BorderSide(color: NimexxColors.borderSubtle),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(NimexxTokens.radiusPill),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: NimexxColors.surface,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: NimexxColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: NimexxColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(NimexxTokens.radiusLg),
        side: const BorderSide(color: NimexxColors.borderSubtle),
      ),
      titleTextStyle: NimexxTypography.title(),
      contentTextStyle: NimexxTypography.body(),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: NimexxColors.surfaceElevated,
      contentTextStyle: NimexxTypography.body(color: NimexxColors.textPrimary),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(NimexxTokens.radiusMd),
        side: const BorderSide(color: NimexxColors.borderSubtle),
      ),
    ),
  );
}

