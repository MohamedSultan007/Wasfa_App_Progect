import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class WasfaSemanticColors extends ThemeExtension<WasfaSemanticColors> {
  const WasfaSemanticColors({
    required this.warningContainer,
    required this.onWarningContainer,
    required this.borderSoft,
    required this.serviceBlue,
    required this.serviceAmber,
    required this.serviceRed,
    required this.takenContainer,
    required this.takenText,
    required this.upcomingContainer,
    required this.upcomingText,
    required this.reviewContainer,
    required this.reviewText,
  });

  final Color warningContainer;
  final Color onWarningContainer;
  final Color borderSoft;
  final Color serviceBlue;
  final Color serviceAmber;
  final Color serviceRed;
  final Color takenContainer;
  final Color takenText;
  final Color upcomingContainer;
  final Color upcomingText;
  final Color reviewContainer;
  final Color reviewText;

  @override
  WasfaSemanticColors copyWith({
    Color? warningContainer,
    Color? onWarningContainer,
    Color? borderSoft,
    Color? serviceBlue,
    Color? serviceAmber,
    Color? serviceRed,
    Color? takenContainer,
    Color? takenText,
    Color? upcomingContainer,
    Color? upcomingText,
    Color? reviewContainer,
    Color? reviewText,
  }) {
    return WasfaSemanticColors(
      warningContainer: warningContainer ?? this.warningContainer,
      onWarningContainer: onWarningContainer ?? this.onWarningContainer,
      borderSoft: borderSoft ?? this.borderSoft,
      serviceBlue: serviceBlue ?? this.serviceBlue,
      serviceAmber: serviceAmber ?? this.serviceAmber,
      serviceRed: serviceRed ?? this.serviceRed,
      takenContainer: takenContainer ?? this.takenContainer,
      takenText: takenText ?? this.takenText,
      upcomingContainer: upcomingContainer ?? this.upcomingContainer,
      upcomingText: upcomingText ?? this.upcomingText,
      reviewContainer: reviewContainer ?? this.reviewContainer,
      reviewText: reviewText ?? this.reviewText,
    );
  }

  @override
  WasfaSemanticColors lerp(covariant WasfaSemanticColors? other, double t) {
    if (other == null) return this;

    return WasfaSemanticColors(
      warningContainer: Color.lerp(
        warningContainer,
        other.warningContainer,
        t,
      )!,
      onWarningContainer: Color.lerp(
        onWarningContainer,
        other.onWarningContainer,
        t,
      )!,
      borderSoft: Color.lerp(borderSoft, other.borderSoft, t)!,
      serviceBlue: Color.lerp(serviceBlue, other.serviceBlue, t)!,
      serviceAmber: Color.lerp(serviceAmber, other.serviceAmber, t)!,
      serviceRed: Color.lerp(serviceRed, other.serviceRed, t)!,
      takenContainer: Color.lerp(takenContainer, other.takenContainer, t)!,
      takenText: Color.lerp(takenText, other.takenText, t)!,
      upcomingContainer: Color.lerp(
        upcomingContainer,
        other.upcomingContainer,
        t,
      )!,
      upcomingText: Color.lerp(upcomingText, other.upcomingText, t)!,
      reviewContainer: Color.lerp(reviewContainer, other.reviewContainer, t)!,
      reviewText: Color.lerp(reviewText, other.reviewText, t)!,
    );
  }
}

class WasfaPalette {
  const WasfaPalette(this.dark, {this.highContrast = false});
  final bool dark;
  final bool highContrast;
  static WasfaPalette of(BuildContext context) {
    final theme = Theme.of(context);
    return WasfaPalette(
      theme.brightness == Brightness.dark,
      highContrast:
          theme.colorScheme.outlineVariant == theme.colorScheme.onSurface,
    );
  }

  Color get inkBlack => const Color(0xFF030315);
  Color get accentLime => const Color(0xFFBFE699);
  Color get surfaceSoft => surfaceMuted;
  Color get canvas => dark ? const Color(0xFF0B0B12) : const Color(0xFFFFFFFF);
  Color get surface => dark ? const Color(0xFF14141F) : const Color(0xFFFFFFFF);
  Color get surfaceMuted =>
      dark ? const Color(0xFF1E1E2E) : const Color(0xFFF2F1F0);
  Color get inkPrimary =>
      dark ? const Color(0xFFFFFFFF) : const Color(0xFF030315);
  Color get inkSecondary => highContrast
      ? inkPrimary
      : dark
      ? const Color(0xFFA4A4B5)
      : const Color(0xFF6E6E7A);
  Color get borderSubtle => highContrast
      ? inkPrimary
      : dark
      ? const Color(0xFF2C2C40)
      : const Color(0xFFE6E5E3);
  Color get white => const Color(0xFFFFFFFF);
  Color get inkMuted => inkSecondary;
  Color get actionPrimaryFg => dark ? inkBlack : const Color(0xFFFFFFFF);
  Color get warningSurface =>
      dark ? const Color(0xFF33291E) : const Color(0xFFF8EDDA);
  Color get warningInk =>
      dark ? const Color(0xFFE5B87A) : const Color(0xFF775028);
  Color get dangerSurface =>
      dark ? const Color(0xFF362020) : const Color(0xFFFAE6E3);
  Color get dangerInk =>
      dark ? const Color(0xFFF2A6A0) : const Color(0xFF962D28);
  Color get actionPrimaryBg => inkPrimary;
  SystemUiOverlayStyle get overlay =>
      (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: canvas,
        systemNavigationBarColor: canvas,
        systemNavigationBarIconBrightness: dark
            ? Brightness.light
            : Brightness.dark,
      );
}

abstract final class WasfaTheme {
  static final light = _theme(const WasfaPalette(false));
  static final dark = _theme(const WasfaPalette(true));
  static final highContrast = _theme(
    const WasfaPalette(false, highContrast: true),
  );
  static final highContrastDark = _theme(
    const WasfaPalette(true, highContrast: true),
  );
  static ThemeData _theme(WasfaPalette p) {
    final highContrast = p.highContrast;
    final brightness = p.dark ? Brightness.dark : Brightness.light;
    final background = p.canvas,
        surface = p.surface,
        primary = p.actionPrimaryBg,
        onPrimary = p.actionPrimaryFg;
    final text = p.inkPrimary, mutedText = highContrast ? text : p.inkSecondary;
    final danger = p.dangerInk,
        outline = mutedText,
        borderSoft = highContrast ? text : p.borderSubtle;
    final warningContainer = p.warningSurface,
        onWarningContainer = p.warningInk;
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: primary,
          brightness: brightness,
        ).copyWith(
          primary: primary,
          onPrimary: onPrimary,
          primaryContainer: p.surfaceSoft,
          onPrimaryContainer: p.inkPrimary,
          secondary: p.accentLime,
          onSecondary: p.inkBlack,
          secondaryContainer: p.surfaceSoft,
          onSecondaryContainer: p.inkPrimary,
          surface: surface,
          onSurface: text,
          onSurfaceVariant: mutedText,
          surfaceTint: Colors.transparent,
          surfaceContainerLowest: background,
          surfaceContainerLow: surface,
          surfaceContainer: surface,
          surfaceContainerHigh: p.surfaceSoft,
          surfaceContainerHighest: p.surfaceMuted,
          outline: outline,
          outlineVariant: borderSoft,
          error: danger,
          onError: background,
          errorContainer: p.dangerSurface,
          onErrorContainer: danger,
        );
    final shapeRadius = 24.0;
    final actionTextColor = primary;
    final baseTextTheme = ThemeData(
      brightness: brightness,
      colorScheme: colorScheme,
      useMaterial3: true,
    ).textTheme.apply(fontFamily: 'Readex Pro');

    return ThemeData(
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      useMaterial3: true,
      fontFamily: 'Readex Pro',
      textTheme: baseTextTheme.copyWith(
        displayLarge: _headingStyle(
          baseTextTheme.displayLarge,
          FontWeight.w700,
        ),
        displayMedium: _headingStyle(
          baseTextTheme.displayMedium,
          FontWeight.w700,
        ),
        displaySmall: _headingStyle(
          baseTextTheme.displaySmall,
          FontWeight.w700,
        ),
        headlineLarge: baseTextTheme.headlineLarge?.copyWith(
          fontFamily: 'Readex Pro',
          fontVariations: const [FontVariation('wght', 700)],
          color: text,
          fontSize: 26,
          fontWeight: FontWeight.w700,
          height: 1.4,
        ),
        headlineMedium: baseTextTheme.headlineMedium?.copyWith(
          fontFamily: 'Readex Pro',
          fontVariations: const [FontVariation('wght', 700)],
          color: text,
          fontSize: 24,
          fontWeight: FontWeight.w700,
          height: 1.4,
        ),
        headlineSmall: _headingStyle(
          baseTextTheme.headlineSmall,
          FontWeight.w700,
        ),
        titleLarge: baseTextTheme.titleLarge?.copyWith(
          fontFamily: 'Readex Pro',
          fontVariations: const [FontVariation('wght', 700)],
          color: text,
          fontFeatures: const [FontFeature.tabularFigures()],
          fontSize: 20,
          fontWeight: FontWeight.w700,
          height: 1.4,
        ),
        titleMedium: _headingStyle(baseTextTheme.titleMedium, FontWeight.w600),
        titleSmall: _headingStyle(baseTextTheme.titleSmall, FontWeight.w600),
        bodyLarge: baseTextTheme.bodyLarge?.copyWith(
          fontFamily: 'Readex Pro',
          fontVariations: const [FontVariation('wght', 400)],
          color: text,
          fontSize: 16,
          fontWeight: FontWeight.w400,
          height: 1.6,
        ),
        bodyMedium: baseTextTheme.bodyMedium?.copyWith(
          fontFamily: 'Readex Pro',
          fontVariations: const [FontVariation('wght', 400)],
          color: mutedText,
          fontSize: 15,
          fontWeight: FontWeight.w400,
          height: 1.5,
        ),
        bodySmall: baseTextTheme.bodySmall?.copyWith(
          fontFamily: 'Readex Pro',
          fontVariations: const [FontVariation('wght', 400)],
          color: mutedText,
          fontSize: 13,
          fontWeight: FontWeight.w400,
          height: 1.5,
        ),
        labelLarge: baseTextTheme.labelLarge?.copyWith(
          fontFamily: 'Readex Pro',
          fontVariations: const [FontVariation('wght', 600)],
          fontSize: 16,
          fontWeight: FontWeight.w600,
          height: 1.3,
        ),
        labelMedium: baseTextTheme.labelMedium?.copyWith(
          fontFamily: 'Readex Pro',
          fontVariations: const [FontVariation('wght', 500)],
          fontSize: 15,
          fontWeight: FontWeight.w500,
          height: 1.5,
        ),
        labelSmall: baseTextTheme.labelSmall?.copyWith(
          fontFamily: 'Readex Pro',
          fontVariations: const [FontVariation('wght', 500)],
          fontSize: 13,
          fontWeight: FontWeight.w500,
          height: 1.5,
        ),
      ),
      dialogTheme: DialogThemeData(backgroundColor: surface, elevation: 0),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
      ),
      dividerTheme: DividerThemeData(color: borderSoft, thickness: 1, space: 1),
      chipTheme: ChipThemeData(
        backgroundColor: p.dark ? p.surfaceMuted : surface,
        selectedColor: primary,
        checkmarkColor: onPrimary,
        labelStyle: WidgetStateTextStyle.resolveWith(
          (states) => TextStyle(
            fontWeight: FontWeight.w600,
            color: states.contains(WidgetState.selected) ? onPrimary : text,
          ),
        ),
        side: BorderSide.none,
      ),
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: p.overlay,
        backgroundColor: background,
        foregroundColor: text,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: 'Readex Pro',
          fontVariations: const [FontVariation('wght', 700)],
          color: text,
          fontSize: 21,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(shapeRadius),
          side: BorderSide(
            color: highContrast ? outline : borderSoft,
            width: highContrast ? 2 : 1,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: actionTextColor),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: actionTextColor,
          side: BorderSide(color: outline),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surfaceMuted,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: borderSoft),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: borderSoft),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: danger, width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: danger, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: primary,
          foregroundColor: onPrimary,
          minimumSize: const Size.fromHeight(56),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: highContrast
                ? BorderSide(color: text, width: 2)
                : BorderSide.none,
          ),
          textStyle: const TextStyle(
            fontFamily: 'Readex Pro',
            fontVariations: [FontVariation('wght', 700)],
            fontSize: 16,
            fontWeight: FontWeight.w700,
            height: 1.3,
          ),
        ),
      ),
      extensions: [
        WasfaSemanticColors(
          warningContainer: warningContainer,
          onWarningContainer: onWarningContainer,
          borderSoft: borderSoft,
          serviceBlue: p.surfaceSoft,
          serviceAmber: p.surfaceSoft,
          serviceRed: p.dangerSurface,
          takenContainer: p.accentLime,
          takenText: p.inkBlack,
          upcomingContainer: p.surfaceSoft,
          upcomingText: p.inkPrimary,
          reviewContainer: p.warningSurface,
          reviewText: p.warningInk,
        ),
      ],
    );
  }

  static TextStyle? _headingStyle(TextStyle? style, FontWeight weight) {
    return style?.copyWith(
      fontFamily: 'Readex Pro',
      fontVariations: [FontVariation('wght', weight.value.toDouble())],
      fontWeight: weight,
    );
  }
}
