import 'package:flutter/material.dart';
import 'package:lifehub/core/settings/app_settings.dart';

abstract final class LifeHubTheme {
  static const seed = Color(0xFF8B79C6);

  static ThemeData light({
    ThemeAccent accent = ThemeAccent.lavender,
    CardStyle cardStyle = CardStyle.glass,
    CornerStyle cornerStyle = CornerStyle.rounded,
  }) =>
      _theme(Brightness.light, accent, cardStyle, cornerStyle);

  static ThemeData dark({
    ThemeAccent accent = ThemeAccent.lavender,
    CardStyle cardStyle = CardStyle.glass,
    CornerStyle cornerStyle = CornerStyle.rounded,
  }) =>
      _theme(Brightness.dark, accent, cardStyle, cornerStyle);

  static ThemeData _theme(
    Brightness brightness,
    ThemeAccent accent,
    CardStyle cardStyle,
    CornerStyle cornerStyle,
  ) {
    final colors = ColorScheme.fromSeed(
      seedColor: accent.seedColor,
      brightness: brightness,
    );
    final light = brightness == Brightness.light;
    final scaffoldBg = light
        ? Color.alphaBlend(
            colors.primary.withValues(alpha: 0.03),
            const Color(0xFFFCFBFF),
          )
        : Color.alphaBlend(
            colors.primary.withValues(alpha: 0.04),
            const Color(0xFF14131A),
          );
    final cardRadius = cornerStyle.cardRadius;
    final controlRadius = cornerStyle.controlRadius;
    final sheetRadius = cornerStyle.sheetRadius;

    final Color cardColor;
    final double cardElevation;
    final BorderSide cardSide;
    switch (cardStyle) {
      case CardStyle.glass:
        cardColor = light
            ? const Color(0xF2FFFFFF)
            : colors.surfaceContainer.withValues(alpha: .88);
        cardElevation = light ? 1.2 : 0;
        cardSide = BorderSide(
          color: colors.outlineVariant.withValues(alpha: light ? .55 : .42),
        );
      case CardStyle.outlined:
        cardColor = light ? Colors.white : colors.surfaceContainerLow;
        cardElevation = 0;
        cardSide = BorderSide(
          color: colors.outlineVariant.withValues(alpha: light ? .92 : .75),
          width: 1.15,
        );
      case CardStyle.elevated:
        cardColor = light ? Colors.white : colors.surfaceContainerHigh;
        cardElevation = light ? 3.5 : 2.0;
        cardSide = BorderSide(
          color: colors.outlineVariant.withValues(alpha: light ? .22 : .25),
        );
    }

    return ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      scaffoldBackgroundColor: scaffoldBg,
      canvasColor: scaffoldBg,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: colors.onSurface,
        titleTextStyle: TextStyle(
          color: colors.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: cardColor,
        surfaceTintColor: Colors.transparent,
        elevation: cardElevation,
        shadowColor: colors.shadow.withValues(
          alpha: cardStyle == CardStyle.elevated ? 0.16 : 0.08,
        ),
        margin: const EdgeInsets.only(bottom: 12),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: cardSide,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: light
            ? Colors.white.withValues(alpha: .82)
            : colors.surfaceContainerHighest.withValues(alpha: .72),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide(
            color: colors.primary,
            width: 1.5,
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        backgroundColor: light
            ? Color.alphaBlend(
                colors.primary.withValues(alpha: 0.04),
                const Color(0xF7FFFFFF),
              )
            : colors.surfaceContainer.withValues(alpha: .96),
        indicatorColor: colors.primaryContainer,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: light ? const Color(0xFFFFFBFF) : colors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(sheetRadius),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor:
            light ? const Color(0xFFFFFBFF) : colors.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: colors.outlineVariant,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(sheetRadius)),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(controlRadius - 2),
        ),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(controlRadius),
        ),
        elevation: 3,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(controlRadius),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(controlRadius),
          ),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.outlineVariant.withValues(alpha: 0.45),
        thickness: 1,
        space: 1,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        },
      ),
    );
  }
}

class LifeHubBackground extends StatelessWidget {
  const LifeHubBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final gradientColors = dark
        ? [
            Color.alphaBlend(
              colors.primary.withValues(alpha: 0.04),
              const Color(0xFF13121A),
            ),
            Color.alphaBlend(
              colors.primary.withValues(alpha: 0.08),
              const Color(0xFF171622),
            ),
            Color.alphaBlend(
              colors.tertiary.withValues(alpha: 0.06),
              const Color(0xFF121C22),
            ),
          ]
        : [
            Color.alphaBlend(
              colors.primary.withValues(alpha: 0.025),
              const Color(0xFFFFFFFF),
            ),
            Color.alphaBlend(
              colors.primary.withValues(alpha: 0.065),
              const Color(0xFFFCFBFF),
            ),
            Color.alphaBlend(
              colors.tertiary.withValues(alpha: 0.055),
              const Color(0xFFF7FBFD),
            ),
          ];
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gradientColors,
          stops: const [0, .56, 1],
        ),
      ),
      child: child,
    );
  }
}
