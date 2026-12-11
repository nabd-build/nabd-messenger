// The app's look: one seed colour, Material 3, light and dark, with type that
// stays readable when the system font scale is large.
import 'package:material_ui/material_ui.dart';

/// Deep teal reads calm and distinct from the mainstream messengers.
const Color nabdSeed = Color(0xFF0E7C6B);

/// The warm cream ground of the design he chose, with a mint that carries the
/// quiet states (the connection pill, a locked capsule).
const Color nabdCream = Color(0xFFF6F3EC);
const Color nabdMint = Color(0xFFD9EFE9);
const Color nabdMintInk = Color(0xFF0B5A52);
const Color nabdClay = Color(0xFFB8432F);

/// The Arabic face the app ships, so the screen looks the same on every phone.
const String nabdFontFamily = 'NabdArabic';

ThemeData nabdTheme(Brightness brightness) {
  final seeded = ColorScheme.fromSeed(
    seedColor: nabdSeed,
    brightness: brightness,
  );
  final scheme = brightness == Brightness.light
      ? seeded.copyWith(
          surface: nabdCream,
          surfaceContainerLowest: const Color(0xFFFFFFFF),
          surfaceContainerLow: const Color(0xFFFBF8F1),
          surfaceContainer: const Color(0xFFF1EDE2),
          surfaceContainerHigh: const Color(0xFFEBE6D8),
          surfaceContainerHighest: const Color(0xFFE5DFCF),
          secondaryContainer: nabdMint,
          onSecondaryContainer: nabdMintInk,
        )
      : seeded;
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: nabdFontFamily,
    // Digits, colons and the middot come from the system face: the Arabic
    // face carries the letters, not every punctuation mark.
    fontFamilyFallback: const <String>['Roboto'],
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 1,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 20,
        fontWeight: FontWeight.w600,
      ),
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant.withValues(alpha: 0.4), space: 1),
  );
}
