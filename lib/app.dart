import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import 'core/theme/app_theme.dart';
import 'core/theme/theme_provider.dart';
import 'features/auth/login_screen.dart';

/// Root aplikasi Home Wi-Fi.
/// Theme Siang & Malam serta SolarIconTheme line-duotone terpusat di sini.
class HifiApp extends ConsumerWidget {
  const HifiApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);

    return SolarIconTheme(
      style: SolarIconStyle.lineDuotone,
      child: MaterialApp(
        title: 'Home Wi-Fi',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: themeMode,
        home: const LoginScreen(),
      ),
    );
  }
}
