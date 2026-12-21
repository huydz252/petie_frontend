import 'core/notifications_web.dart'
    if (dart.library.io) 'core/notifications.dart';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/app_repository.dart';
import 'presentation/app_bloc.dart';
import 'presentation/home_page.dart';
import 'presentation/rescue_tag_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Notifications.initialize();
  final prefs = await SharedPreferences.getInstance();
  runApp(PetieApp(prefs: prefs));
}

class PetieApp extends StatelessWidget {
  final SharedPreferences prefs;
  final bool demoMode;
  const PetieApp({
    super.key,
    required this.prefs,
    this.demoMode = const bool.fromEnvironment(
      'DEMO_MODE',
      defaultValue: false,
    ),
  });
  @override
  Widget build(BuildContext context) {
    final tagCode = Uri.base.queryParameters['petTag'];
    return BlocProvider(
      create: (_) => AppBloc(AppRepository(prefs, demo: demoMode)),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Petie • PawConnect',
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        home: Builder(
          builder: (context) => tagCode == null
              ? const HomePage()
              : PublicRescueTagPage(
                  repository: context.read<AppBloc>().repository,
                  code: tagCode,
                ),
        ),
      ),
    );
  }

  ThemeData _theme(Brightness brightness) => ThemeData(
    useMaterial3: true,
    fontFamily: 'Nunito',
    brightness: brightness,
    scaffoldBackgroundColor: brightness == Brightness.light
        ? const Color(0xFFFEFEFE)
        : const Color(0xFF121212),
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFFC13584),
      brightness: brightness,
      primary: const Color(0xFFC13584),
      secondary: const Color(0xFFFF7A59),
    ),
    appBarTheme: AppBarTheme(
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      backgroundColor: brightness == Brightness.light
          ? Colors.white
          : const Color(0xFF121212),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: brightness == Brightness.light
          ? const Color(0xFFF5F5F5)
          : const Color(0xFF242424),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: brightness == Brightness.light
          ? const Color(0xFFF7F3F5)
          : const Color(0xFF242024),
      selectedColor: const Color(0xFFC13584).withValues(alpha: .18),
      disabledColor: brightness == Brightness.light
          ? const Color(0xFFECE7EA)
          : const Color(0xFF302D30),
      side: BorderSide(
        color: brightness == Brightness.light
            ? const Color(0xFFE8DDE3)
            : const Color(0xFF423B40),
      ),
      shape: const StadiumBorder(),
      labelStyle: TextStyle(
        fontWeight: FontWeight.w700,
        color: brightness == Brightness.dark ? Colors.white : Colors.black87,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
    ),
    cardTheme: CardThemeData(
      color: brightness == Brightness.light
          ? Colors.white
          : const Color(0xFF1D1D1D),
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: brightness == Brightness.light
              ? const Color(0xFFEDEDED)
              : const Color(0xFF333333),
        ),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 68,
      backgroundColor: brightness == Brightness.light
          ? Colors.white
          : const Color(0xFF171717),
      indicatorColor: Colors.transparent,
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: brightness == Brightness.light ? Colors.black87 : Colors.white,
        ),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: brightness == Brightness.light
          ? Colors.white
          : const Color(0xFF1D1D1D),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: TextStyle(
        color: brightness == Brightness.light ? Colors.black87 : Colors.white,
        fontSize: 22,
        fontWeight: FontWeight.w900,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xFFC13584),
        foregroundColor: Colors.white,
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: brightness == Brightness.light
          ? const Color(0xFF2A2026)
          : const Color(0xFFF9EEF3),
      contentTextStyle: TextStyle(
        color: brightness == Brightness.light
            ? Colors.white
            : const Color(0xFF2A2026),
        fontWeight: FontWeight.w700,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}
