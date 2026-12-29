import 'package:material_ui/material_ui.dart';

import 'escape_mark.dart' show escapeBlack, escapeWhite, escapeSun;
import 'motion.dart';

const studioBackground = escapeBlack;
const surface = Color(0xff171717);
const studioRaised = Color(0xff262626);
const studioOutline = Color(0xff868686);
const studioText = escapeWhite;
const muted = Color(0xffb8b8b8);
const accent = escapeSun;

abstract final class StudioType {
  static const display = TextStyle(
    fontFamily: 'SpaceGrotesk',
    fontSize: 56,
    height: 1.08,
    fontWeight: FontWeight.w700,
    letterSpacing: -2.2,
  );
  static const heading = TextStyle(
    fontFamily: 'SpaceGrotesk',
    fontSize: 24,
    height: 1.16,
    fontWeight: FontWeight.w700,
    letterSpacing: -.5,
  );
  static const body = TextStyle(
    fontFamily: 'Manrope',
    fontSize: 16,
    height: 1.4,
    fontWeight: FontWeight.w500,
  );
  static const label = TextStyle(
    fontFamily: 'Manrope',
    fontSize: 13,
    height: 1.3,
    fontWeight: FontWeight.w700,
  );
}

const _text = TextTheme(
  displayLarge: StudioType.display,
  displayMedium: StudioType.display,
  displaySmall: StudioType.display,
  headlineLarge: StudioType.heading,
  headlineMedium: StudioType.heading,
  headlineSmall: StudioType.heading,
  titleLarge: StudioType.heading,
  titleMedium: StudioType.body,
  titleSmall: StudioType.label,
  bodyLarge: StudioType.body,
  bodyMedium: StudioType.body,
  bodySmall: StudioType.label,
  labelLarge: StudioType.label,
  labelMedium: StudioType.label,
  labelSmall: StudioType.label,
);

ButtonStyle _action(
  ColorScheme scheme,
  Color foreground, {
  bool filled = false,
  bool outlined = false,
}) {
  return ButtonStyle(
    textStyle: const WidgetStatePropertyAll(StudioType.label),
    animationDuration: Duration.zero,
    shape: const WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
    ),
    foregroundBuilder: (context, states, child) {
      if (!studioMotion(context)) return child ?? const SizedBox.shrink();
      final down = states.contains(WidgetState.pressed);
      return AnimatedScale(
        duration: Duration(milliseconds: down ? 80 : 160),
        curve: Curves.easeOutCubic,
        scale: down
            ? .96
            : states.contains(WidgetState.hovered)
            ? 1.02
            : 1,
        child: child,
      );
    },
    minimumSize: const WidgetStatePropertyAll(Size.square(48)),
    tapTargetSize: MaterialTapTargetSize.padded,
    foregroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) return scheme.onSurfaceVariant;
      if (!filled && states.contains(WidgetState.selected)) {
        return scheme.onSurface;
      }
      return foreground;
    }),
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return filled ? scheme.surfaceContainerHigh : null;
      }
      if (filled) return accent;
      if (states.contains(WidgetState.selected)) {
        return scheme.surfaceContainerHigh;
      }
      return null;
    }),
    overlayColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) return Colors.transparent;
      final ink = filled ? studioBackground : scheme.onSurface;
      if (states.contains(WidgetState.pressed)) {
        return ink.withValues(alpha: .16);
      }
      if (states.contains(WidgetState.focused)) {
        return ink.withValues(alpha: .14);
      }
      if (states.contains(WidgetState.hovered)) {
        return ink.withValues(alpha: .08);
      }
      return Colors.transparent;
    }),
    side: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) return BorderSide.none;
      if (states.contains(WidgetState.focused)) {
        return BorderSide(
          color: filled ? studioBackground : scheme.onSurface,
          width: 2,
        );
      }
      return outlined ? BorderSide(color: scheme.outline) : BorderSide.none;
    }),
  );
}

ThemeData studioTheme({bool dark = true}) {
  final background = dark ? studioBackground : const Color(0xfff6f6f6);
  final panel = dark ? surface : Colors.white;
  final raised = dark ? studioRaised : const Color(0xffe7e7e7);
  final ink = dark ? studioText : const Color(0xff101010);
  final secondaryInk = dark ? muted : const Color(0xff535353);
  final line = dark ? studioOutline : const Color(0xff797979);
  final brand = dark ? escapeSun : const Color(0xff715000);
  final onBrand = dark ? studioBackground : Colors.white;
  final edge = BorderSide(
    color: dark ? const Color(0x33ffffff) : const Color(0xffd6d6d6),
  );
  final focus = BorderSide(color: ink, width: 2);
  final hover = ink.withValues(alpha: .08);
  final focusWash = ink.withValues(alpha: .14);
  final scheme = ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    primary: brand,
    onPrimary: onBrand,
    primaryContainer: raised,
    onPrimaryContainer: brand,
    secondary: brand,
    onSecondary: onBrand,
    secondaryContainer: raised,
    onSecondaryContainer: ink,
    tertiary: brand,
    onTertiary: onBrand,
    error: ink,
    onError: dark ? Colors.black : Colors.white,
    errorContainer: raised,
    onErrorContainer: ink,
    surface: panel,
    onSurface: ink,
    onSurfaceVariant: secondaryInk,
    surfaceDim: background,
    surfaceContainerLowest: background,
    surfaceContainerLow: panel,
    surfaceContainer: panel,
    surfaceContainerHigh: raised,
    surfaceContainerHighest: raised,
    surfaceBright: raised,
    surfaceTint: Colors.transparent,
    outline: line,
    outlineVariant: edge.color,
    inverseSurface: ink,
    onInverseSurface: background,
    inversePrimary: background,
  );
  final chipLabel = StudioType.label.copyWith(
    color: WidgetStateColor.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) return secondaryInk;
      return states.contains(WidgetState.selected) ? brand : ink;
    }),
  );
  return ThemeData(
    colorScheme: scheme,
    pageTransitionsTheme: const StudioTransitions(),
    fontFamily: 'Manrope',
    textTheme: _text.apply(bodyColor: ink, displayColor: ink),
    scaffoldBackgroundColor: background,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
    disabledColor: secondaryInk,
    hoverColor: hover,
    focusColor: focusWash,
    highlightColor: ink.withValues(alpha: .16),
    splashColor: hover,
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: ink,
      selectionColor: ink.withValues(alpha: .30),
      selectionHandleColor: brand,
    ),
    dividerTheme: DividerThemeData(color: edge.color, space: 1),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: background,
      labelStyle: StudioType.label.copyWith(color: secondaryInk),
      hintStyle: StudioType.body.copyWith(color: secondaryInk),
      border: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
      enabledBorder: OutlineInputBorder(
        borderSide: BorderSide(color: line),
        borderRadius: BorderRadius.circular(12),
      ),
      focusedBorder: OutlineInputBorder(
        borderSide: focus,
        borderRadius: BorderRadius.circular(12),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelStyle: StudioType.label,
      unselectedLabelStyle: StudioType.label,
      labelColor: brand,
      unselectedLabelColor: secondaryInk,
      dividerColor: edge.color,
      indicatorColor: brand,
    ),
    appBarTheme: AppBarThemeData(
      centerTitle: false,
      elevation: 0,
      backgroundColor: background,
      foregroundColor: ink,
      scrolledUnderElevation: 0,
      titleTextStyle: StudioType.heading.copyWith(color: ink),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: _action(scheme, studioBackground, filled: true),
    ),
    textButtonTheme: TextButtonThemeData(style: _action(scheme, ink)),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: _action(scheme, ink, outlined: true),
    ),
    iconButtonTheme: IconButtonThemeData(style: _action(scheme, ink)),
    chipTheme: ChipThemeData(
      color: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return panel;
        if (states.contains(WidgetState.selected)) return raised;
        return states.contains(WidgetState.hovered) ? raised : panel;
      }),
      side: WidgetStateBorderSide.resolveWith((states) {
        if (states.contains(WidgetState.focused)) {
          return focus;
        }
        return states.contains(WidgetState.selected)
            ? BorderSide(color: brand)
            : edge;
      }),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      labelStyle: chipLabel,
      secondaryLabelStyle: chipLabel,
      checkmarkColor: brand,
      pressElevation: 0,
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 3,
      activeTrackColor: brand,
      inactiveTrackColor: line,
      thumbColor: brand,
      overlayColor: focusWash,
      disabledActiveTrackColor: secondaryInk,
      disabledInactiveTrackColor: raised,
      disabledThumbColor: secondaryInk,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: panel,
      shape: RoundedRectangleBorder(
        side: edge,
        borderRadius: const BorderRadius.all(Radius.circular(24)),
      ),
      titleTextStyle: StudioType.heading.copyWith(color: ink),
      contentTextStyle: StudioType.body.copyWith(color: ink),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      constraints: const BoxConstraints(maxWidth: 600),
      backgroundColor: panel,
      modalBackgroundColor: panel,
      shape: RoundedRectangleBorder(
        side: edge,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      dragHandleColor: secondaryInk,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: raised.withValues(alpha: .96),
      contentTextStyle: StudioType.body.copyWith(color: ink),
      actionTextColor: brand,
      disabledActionTextColor: secondaryInk,
      shape: RoundedRectangleBorder(
        side: edge,
        borderRadius: const BorderRadius.all(Radius.circular(14)),
      ),
    ),
  );
}
