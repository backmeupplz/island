import "package:material_ui/material_ui.dart";

const monospace = TextStyle(
  fontFamily: "Menlo",
  fontFamilyFallback: ["monospace", "Courier"],
  fontSize: 13,
);

final lightTheme = _theme(
  const ColorScheme.light(
    surface: Color(0xFFF7F6F2),
    onSurface: Color(0xFF1B1B19),
    onSurfaceVariant: Color(0xFF6B6A65),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    outline: Color(0xFFDAD8D1),
    outlineVariant: Color(0xFFE4E2DC),
    primary: Color(0xFF3F7D2C),
    tertiary: Color(0xFF8A5A1F),
    error: Color(0xFF8A5A1F),
  ),
);

final darkTheme = _theme(
  const ColorScheme.dark(
    surface: Color(0xFF1B1B19),
    onSurface: Color(0xFFF7F6F2),
    onSurfaceVariant: Color(0xFFA6A49E),
    surfaceContainerLowest: Color(0xFF242421),
    outline: Color(0xFF4A4944),
    outlineVariant: Color(0xFF34332F),
    primary: Color(0xFF9CCB6E),
    onPrimary: Color(0xFF1B1B19),
    tertiary: Color(0xFFD9A867),
    error: Color(0xFFD9A867),
  ),
);

ThemeData _theme(ColorScheme colors) {
  final rounded = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(14),
  );
  const label = TextStyle(fontSize: 16, fontWeight: FontWeight.w500);
  return ThemeData(
    useMaterial3: true,
    brightness: colors.brightness,
    colorScheme: colors,
    fontFamily: "Inter",
    scaffoldBackgroundColor: colors.surface,
    splashFactory: NoSplash.splashFactory,
    textTheme: TextTheme(
      headlineLarge: const TextStyle(
        fontSize: 32,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.64,
        height: 1.15,
      ),
      titleLarge: const TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.22,
      ),
      titleMedium: const TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.18,
      ),
      bodyLarge: const TextStyle(fontSize: 16, height: 1.5),
      bodyMedium: TextStyle(
        fontSize: 14,
        height: 1.5,
        color: colors.onSurfaceVariant,
      ),
      labelMedium: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: colors.onSurfaceVariant,
      ),
    ).apply(bodyColor: colors.onSurface, displayColor: colors.onSurface),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      foregroundColor: colors.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: 0,
      titleTextStyle: TextStyle(
        fontFamily: "Inter",
        fontSize: 22,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.22,
        color: colors.onSurface,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: colors.onSurface,
        foregroundColor: colors.surface,
        minimumSize: const Size.fromHeight(52),
        shape: rounded,
        textStyle: label,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.onSurface,
        minimumSize: const Size.fromHeight(44),
        side: BorderSide(color: colors.outline),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: label.copyWith(fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: colors.primary,
        minimumSize: const Size(44, 44),
        textStyle: label.copyWith(fontSize: 15),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainerLowest,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colors.outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colors.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colors.primary),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: colors.outlineVariant,
      thickness: 1,
      space: 1,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: colors.primary),
  );
}
