import 'package:material_ui/material_ui.dart';

const studioBackground = Color(0xff101010);
const surface = Color(0xff1b1b1b);
const studioRaised = Color(0xff2c2c2c);
const studioOutline = Color(0xff868686);
const studioText = Color(0xfff6f2ea);
const muted = Color(0xffb8b8b8);
const accent = Color(0xffff6045);

abstract final class StudioType {
  static const display = TextStyle(
    fontFamily: 'SpaceGrotesk',
    fontSize: 44,
    height: 1.08,
    fontWeight: FontWeight.w700,
    letterSpacing: -1.6,
  );
  static const heading = TextStyle(
    fontFamily: 'SpaceGrotesk',
    fontSize: 22,
    height: 1.2,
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

const _hover = Color(0x14ffffff);
const _focus = Color(0x24ffffff);
const _press = Color(0x29ffffff);
const _border = BorderSide(color: studioOutline);
const _focusBorder = BorderSide(color: Colors.white, width: 2);
const _rim = BorderSide(color: Color(0x33ffffff), width: 1);
const _glass = Color(0xf51b1b1b);

ButtonStyle _action(
  Color foreground, {
  bool filled = false,
  bool outlined = false,
}) {
  return ButtonStyle(
    textStyle: const WidgetStatePropertyAll(StudioType.label),
    minimumSize: const WidgetStatePropertyAll(Size.square(48)),
    tapTargetSize: MaterialTapTargetSize.padded,
    foregroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) return muted;
      if (!filled && states.contains(WidgetState.selected)) return Colors.white;
      return foreground;
    }),
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return filled ? studioRaised : null;
      }
      if (filled) return accent;
      if (states.contains(WidgetState.selected)) return studioRaised;
      return null;
    }),
    overlayColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) return Colors.transparent;
      if (states.contains(WidgetState.pressed)) {
        return filled ? const Color(0x30000000) : _press;
      }
      if (states.contains(WidgetState.focused)) {
        return filled ? const Color(0x20000000) : _focus;
      }
      if (states.contains(WidgetState.hovered)) {
        return filled ? const Color(0x14000000) : _hover;
      }
      return Colors.transparent;
    }),
    side: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) return BorderSide.none;
      if (states.contains(WidgetState.focused)) {
        return filled
            ? const BorderSide(color: studioBackground, width: 2)
            : _focusBorder;
      }
      return outlined ? _border : BorderSide.none;
    }),
  );
}

ThemeData studioTheme() {
  const scheme = ColorScheme.dark(
    primary: accent,
    onPrimary: studioBackground,
    primaryContainer: studioRaised,
    onPrimaryContainer: accent,
    secondary: accent,
    onSecondary: studioBackground,
    secondaryContainer: studioRaised,
    onSecondaryContainer: studioText,
    tertiary: accent,
    onTertiary: studioBackground,
    error: Colors.white,
    onError: Colors.black,
    errorContainer: studioRaised,
    onErrorContainer: Colors.white,
    surface: surface,
    onSurface: studioText,
    onSurfaceVariant: muted,
    surfaceDim: studioBackground,
    surfaceContainerLowest: studioBackground,
    surfaceContainerLow: surface,
    surfaceContainer: surface,
    surfaceContainerHigh: studioRaised,
    surfaceContainerHighest: studioRaised,
    surfaceBright: studioRaised,
    surfaceTint: Colors.transparent,
    outline: studioOutline,
    outlineVariant: studioRaised,
    inverseSurface: studioText,
    onInverseSurface: studioBackground,
    inversePrimary: studioBackground,
  );
  final chipLabel = StudioType.label.copyWith(
    color: WidgetStateColor.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) return muted;
      return states.contains(WidgetState.selected)
          ? studioBackground
          : studioText;
    }),
  );
  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'Manrope',
    textTheme: _text.apply(bodyColor: studioText, displayColor: studioText),
    scaffoldBackgroundColor: studioBackground,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
    disabledColor: muted,
    hoverColor: _hover,
    focusColor: _focus,
    highlightColor: _press,
    splashColor: _hover,
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: Colors.white,
      selectionColor: Color(0x4dffffff),
      selectionHandleColor: accent,
    ),
    appBarTheme: AppBarThemeData(
      backgroundColor: studioBackground,
      foregroundColor: studioText,
      scrolledUnderElevation: 0,
      titleTextStyle: StudioType.heading.copyWith(color: studioText),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: _action(studioBackground, filled: true),
    ),
    textButtonTheme: TextButtonThemeData(style: _action(accent)),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: _action(studioText, outlined: true),
    ),
    iconButtonTheme: IconButtonThemeData(style: _action(studioText)),
    chipTheme: ChipThemeData(
      color: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return surface;
        if (states.contains(WidgetState.selected)) return accent;
        return states.contains(WidgetState.hovered) ? studioRaised : surface;
      }),
      side: WidgetStateBorderSide.resolveWith((states) {
        if (states.contains(WidgetState.focused)) {
          return states.contains(WidgetState.selected)
              ? const BorderSide(color: studioBackground, width: 2)
              : _focusBorder;
        }
        return states.contains(WidgetState.selected) ? BorderSide.none : _rim;
      }),
      shape: const StadiumBorder(),
      labelStyle: chipLabel,
      secondaryLabelStyle: chipLabel,
      checkmarkColor: studioBackground,
      pressElevation: 0,
    ),
    sliderTheme: const SliderThemeData(
      trackHeight: 4,
      activeTrackColor: accent,
      inactiveTrackColor: studioOutline,
      thumbColor: accent,
      overlayColor: _focus,
      disabledActiveTrackColor: muted,
      disabledInactiveTrackColor: studioRaised,
      disabledThumbColor: muted,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: _glass,
      shape: const RoundedRectangleBorder(
        side: _rim,
        borderRadius: BorderRadius.all(Radius.circular(24)),
      ),
      titleTextStyle: StudioType.heading.copyWith(color: studioText),
      contentTextStyle: StudioType.body.copyWith(color: studioText),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: _glass,
      modalBackgroundColor: _glass,
      shape: RoundedRectangleBorder(
        side: _rim,
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      dragHandleColor: muted,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xf52c2c2c),
      contentTextStyle: StudioType.body.copyWith(color: studioText),
      actionTextColor: accent,
      disabledActionTextColor: muted,
      shape: const RoundedRectangleBorder(
        side: _rim,
        borderRadius: BorderRadius.all(Radius.circular(14)),
      ),
    ),
  );
}
