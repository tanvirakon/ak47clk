// lib/main.dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'home_shell.dart';
import 'onboarding/onboarding_page.dart';
import 'platform/native_api.dart';
import 'theme_provider.dart';
import 'ui/ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  NativeApi.listen(); // native -> Dart events (notification buttons, stats, open tab)
  final prefs = await SharedPreferences.getInstance(); // tiny; avoids a light/dark flash on start
  runApp(MyApp(prefs: prefs));
}

class MyApp extends StatelessWidget {
  final SharedPreferences prefs;
  const MyApp({super.key, required this.prefs});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ThemeProvider(prefs),
      child: Consumer<ThemeProvider>(
        builder: (context, themeProvider, _) {
          return MaterialApp(
            title: 'First Ring',
            debugShowCheckedModeBanner: false,
            theme: _buildLightTheme(themeProvider.accent.light),
            darkTheme: _buildDarkTheme(themeProvider.accent.dark),
            themeMode: themeProvider.themeMode, // light unless the user turned on Dark mode
            // First run: welcome + permission setup, then the tabs.
            home: prefs.getBool(onboardedPref) == true ? const HomeShell() : OnboardingPage(prefs: prefs),
            // Respect the phone's font size, but cap it: the tab bar, dial and wheel pickers are fixed geometry.
            builder: (context, child) => MediaQuery.withClampedTextScaling(maxScaleFactor: 1.4, child: child!),
          );
        },
      ),
    );
  }

  // Accent comes from Settings (ThemeProvider.accents); pages read it via colorScheme.primary.
  // Surfaces come from the "Night calm" palette (lib/ui/app_colors.dart).
  ThemeData _buildLightTheme(Color accent) => _theme(Brightness.light, accent, AppColors.day);

  ThemeData _buildDarkTheme(Color accent) => _theme(Brightness.dark, accent, AppColors.night);

  ThemeData _theme(Brightness brightness, Color accent, AppColors c) {
    final isDark = brightness == Brightness.dark;
    final bg = c.bg, surface = c.surface, fg = c.text;
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
    ).copyWith(
      primary: accent,
      onPrimary: isDark ? Colors.black : Colors.white,
      surface: bg,
      onSurface: fg,
      surfaceContainerHighest: c.surfaceHigh,
      outline: c.outline,
      error: c.danger,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: brightness,
      extensions: [c],
      visualDensity: VisualDensity.adaptivePlatformDensity,
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      cardColor: surface,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        foregroundColor: fg,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surfaceHigh,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: c.faint,
        shape: const RoundedRectangleBorder(borderRadius: Radii.sheet),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface,
        hintStyle: TextStyle(color: c.faint),
        contentPadding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.s), borderSide: BorderSide(color: c.outline)),
        enabledBorder:
            OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.s), borderSide: BorderSide(color: c.outline)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(Radii.s), borderSide: BorderSide(color: accent, width: 1.5)),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: accent,
        selectionColor: accent.withValues(alpha: 0.3),
        selectionHandleColor: accent,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: accent),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        side: BorderSide(color: c.dim, width: 1.5),
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? accent : null),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? (isDark ? Colors.black : Colors.white)
              : (isDark ? const Color(0xFF8E9099) : Colors.white),
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? accent
              : (isDark ? const Color(0xFF2E3036) : const Color(0xFFD5D7DD)),
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: Colors.transparent,
        labelStyle: TextStyle(color: fg, fontSize: 14),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surfaceHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.l)),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: accent),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF26304A) : const Color(0xFF1B2133),
        contentTextStyle: const TextStyle(color: Colors.white),
        actionTextColor: isDark ? accent : const Color(0xFFB7CCFF),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.s + 4)),
      ),
      dividerColor: c.outline,
      dividerTheme: DividerThemeData(color: c.outline, thickness: 1, space: 1),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 68,
        indicatorColor: accent.withValues(alpha: isDark ? 0.22 : 0.14),
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
              color: s.contains(WidgetState.selected) ? accent : fg.withValues(alpha: 0.55),
            )),
        labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
              fontSize: 12,
              fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w400,
              color: s.contains(WidgetState.selected) ? accent : fg.withValues(alpha: 0.55),
            )),
      ),
    );
  }
}

