import 'package:simple_live_app/app/theme/legacy_material.dart';
import 'package:material_ui/material_ui.dart' as material_ui;

/// Converts the palette returned by dynamic_color 2.x for the existing
/// GetMaterialApp. Preserve the current Material 3 roles, including fixed
/// accents and the surface palette.
ColorScheme toAppColorScheme(material_ui.ColorScheme colors) {
  return ColorScheme(
    brightness: colors.brightness,
    primary: colors.primary,
    onPrimary: colors.onPrimary,
    primaryContainer: colors.primaryContainer,
    onPrimaryContainer: colors.onPrimaryContainer,
    primaryFixed: colors.primaryFixed,
    primaryFixedDim: colors.primaryFixedDim,
    onPrimaryFixed: colors.onPrimaryFixed,
    onPrimaryFixedVariant: colors.onPrimaryFixedVariant,
    secondary: colors.secondary,
    onSecondary: colors.onSecondary,
    secondaryContainer: colors.secondaryContainer,
    onSecondaryContainer: colors.onSecondaryContainer,
    secondaryFixed: colors.secondaryFixed,
    secondaryFixedDim: colors.secondaryFixedDim,
    onSecondaryFixed: colors.onSecondaryFixed,
    onSecondaryFixedVariant: colors.onSecondaryFixedVariant,
    tertiary: colors.tertiary,
    onTertiary: colors.onTertiary,
    tertiaryContainer: colors.tertiaryContainer,
    onTertiaryContainer: colors.onTertiaryContainer,
    tertiaryFixed: colors.tertiaryFixed,
    tertiaryFixedDim: colors.tertiaryFixedDim,
    onTertiaryFixed: colors.onTertiaryFixed,
    onTertiaryFixedVariant: colors.onTertiaryFixedVariant,
    error: colors.error,
    onError: colors.onError,
    errorContainer: colors.errorContainer,
    onErrorContainer: colors.onErrorContainer,
    surface: colors.surface,
    onSurface: colors.onSurface,
    surfaceDim: colors.surfaceDim,
    surfaceBright: colors.surfaceBright,
    surfaceContainerLowest: colors.surfaceContainerLowest,
    surfaceContainerLow: colors.surfaceContainerLow,
    surfaceContainer: colors.surfaceContainer,
    surfaceContainerHigh: colors.surfaceContainerHigh,
    surfaceContainerHighest: colors.surfaceContainerHighest,
    onSurfaceVariant: colors.onSurfaceVariant,
    outline: colors.outline,
    outlineVariant: colors.outlineVariant,
    shadow: colors.shadow,
    scrim: colors.scrim,
    inverseSurface: colors.inverseSurface,
    onInverseSurface: colors.onInverseSurface,
    inversePrimary: colors.inversePrimary,
    surfaceTint: colors.surfaceTint,
  );
}

/// Supplies the standalone Material theme and localizations used by
/// SmartDialog while Get and application widgets still use Flutter Material.
class AppSmartDialogTheme extends StatelessWidget {
  const AppSmartDialogTheme({required this.child, super.key});

  final Widget child;

  static Widget material(Widget child) {
    // The overlay contains both the plugin's widgets and application-provided
    // dialogs. Each Material library needs its own ancestor for ink and sliders.
    return material_ui.Material(
      type: material_ui.MaterialType.transparency,
      child: Material(type: MaterialType.transparency, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    return Localizations.override(
      context: context,
      delegates: material_ui.GlobalMaterialLocalizations.delegates,
      child: material_ui.Theme(
        data: material_ui.ThemeData(
          platform: theme.platform,
          brightness: theme.brightness,
          colorScheme: _toPluginColorScheme(theme.colorScheme),
          useMaterial3: theme.useMaterial3,
          visualDensity: material_ui.VisualDensity(
            horizontal: theme.visualDensity.horizontal,
            vertical: theme.visualDensity.vertical,
          ),
          textTheme: material_ui.TextTheme(
            displayLarge: text.displayLarge,
            displayMedium: text.displayMedium,
            displaySmall: text.displaySmall,
            headlineLarge: text.headlineLarge,
            headlineMedium: text.headlineMedium,
            headlineSmall: text.headlineSmall,
            titleLarge: text.titleLarge,
            titleMedium: text.titleMedium,
            titleSmall: text.titleSmall,
            bodyLarge: text.bodyLarge,
            bodyMedium: text.bodyMedium,
            bodySmall: text.bodySmall,
            labelLarge: text.labelLarge,
            labelMedium: text.labelMedium,
            labelSmall: text.labelSmall,
          ),
          canvasColor: theme.canvasColor,
          cardColor: theme.cardColor,
          scaffoldBackgroundColor: theme.scaffoldBackgroundColor,
          dividerColor: theme.dividerColor,
          disabledColor: theme.disabledColor,
          highlightColor: theme.highlightColor,
          hoverColor: theme.hoverColor,
          focusColor: theme.focusColor,
          splashColor: theme.splashColor,
          shadowColor: theme.shadowColor,
          splashFactory: material_ui.NoSplash.splashFactory,
        ),
        child: child,
      ),
    );
  }
}

material_ui.ColorScheme _toPluginColorScheme(ColorScheme colors) {
  return material_ui.ColorScheme(
    brightness: colors.brightness,
    primary: colors.primary,
    onPrimary: colors.onPrimary,
    primaryContainer: colors.primaryContainer,
    onPrimaryContainer: colors.onPrimaryContainer,
    primaryFixed: colors.primaryFixed,
    primaryFixedDim: colors.primaryFixedDim,
    onPrimaryFixed: colors.onPrimaryFixed,
    onPrimaryFixedVariant: colors.onPrimaryFixedVariant,
    secondary: colors.secondary,
    onSecondary: colors.onSecondary,
    secondaryContainer: colors.secondaryContainer,
    onSecondaryContainer: colors.onSecondaryContainer,
    secondaryFixed: colors.secondaryFixed,
    secondaryFixedDim: colors.secondaryFixedDim,
    onSecondaryFixed: colors.onSecondaryFixed,
    onSecondaryFixedVariant: colors.onSecondaryFixedVariant,
    tertiary: colors.tertiary,
    onTertiary: colors.onTertiary,
    tertiaryContainer: colors.tertiaryContainer,
    onTertiaryContainer: colors.onTertiaryContainer,
    tertiaryFixed: colors.tertiaryFixed,
    tertiaryFixedDim: colors.tertiaryFixedDim,
    onTertiaryFixed: colors.onTertiaryFixed,
    onTertiaryFixedVariant: colors.onTertiaryFixedVariant,
    error: colors.error,
    onError: colors.onError,
    errorContainer: colors.errorContainer,
    onErrorContainer: colors.onErrorContainer,
    surface: colors.surface,
    onSurface: colors.onSurface,
    surfaceDim: colors.surfaceDim,
    surfaceBright: colors.surfaceBright,
    surfaceContainerLowest: colors.surfaceContainerLowest,
    surfaceContainerLow: colors.surfaceContainerLow,
    surfaceContainer: colors.surfaceContainer,
    surfaceContainerHigh: colors.surfaceContainerHigh,
    surfaceContainerHighest: colors.surfaceContainerHighest,
    onSurfaceVariant: colors.onSurfaceVariant,
    outline: colors.outline,
    outlineVariant: colors.outlineVariant,
    shadow: colors.shadow,
    scrim: colors.scrim,
    inverseSurface: colors.inverseSurface,
    onInverseSurface: colors.onInverseSurface,
    inversePrimary: colors.inversePrimary,
    surfaceTint: colors.surfaceTint,
  );
}
