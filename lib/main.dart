import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'pages/accounts_page.dart';
import 'data/settings.dart';
import 'app_info.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await loadAppearance();
  runApp(const IptvApp());
}

class IptvApp extends StatelessWidget {
  const IptvApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeModeNotifier,
      builder: (_, mode, _) => ValueListenableBuilder<Color>(
        valueListenable: accentNotifier,
        builder: (_, accent, _) => MaterialApp(
          title: appName,
          debugShowCheckedModeBanner: false,
          themeMode: mode,
          theme: _buildTheme(accent, Brightness.light),
          darkTheme: _buildTheme(accent, Brightness.dark),
          home: const AccountsPage(),
        ),
      ),
    );
  }
}

ThemeData _buildTheme(Color seed, Brightness b) {
  final dark = b == Brightness.dark;
  final bg = dark ? const Color(0xFF0C0F14) : const Color(0xFFF4F6FA);
  final surface = dark ? const Color(0xFF151922) : Colors.white;
  final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: b)
      .copyWith(surface: surface);
  final border = scheme.outlineVariant.withValues(alpha: dark ? 0.3 : 0.6);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    focusColor: scheme.primary.withValues(alpha: 0.24),
    hoverColor: scheme.primary.withValues(alpha: 0.08),
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: border),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark
          ? Colors.white.withValues(alpha: 0.04)
          : Colors.black.withValues(alpha: 0.03),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: border),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    listTileTheme: ListTileThemeData(
      selectedTileColor: scheme.primary.withValues(alpha: 0.14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: bg,
      indicatorColor: scheme.primary.withValues(alpha: 0.2),
    ),
  );
}