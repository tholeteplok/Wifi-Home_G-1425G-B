import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/core/constants/app_constants.dart';
import 'package:hifi_app/core/theme/app_theme.dart';
import 'package:hifi_app/core/theme/theme_provider.dart';
import 'package:hifi_app/models/device.dart';
import 'package:hifi_app/widgets/device_tile.dart';
import 'package:hifi_app/widgets/hero_banner_card.dart';
import 'package:hifi_app/widgets/status_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Stage 3 UI Reliability & Centralized Widgets', () {
    test('ThemeModeNotifier does not overwrite explicit setThemeMode with _load',
        () async {
      SharedPreferences.setMockInitialValues({
        AppConstants.prefThemeMode: 'light',
      });

      final notifier = ThemeModeNotifier();
      await notifier.setThemeMode(ThemeMode.dark);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(notifier.state, ThemeMode.dark);
      notifier.dispose();
    });

    testWidgets('DeviceTile renders cleanly without false icon crashes',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: Column(
              children: [
                DeviceTile(
                  device: Device(
                    mac: 'AA:BB:CC:DD:EE:FF',
                    hostname: 'GPS-Tracker',
                  ),
                ),
                DeviceTile(
                  device: Device(
                    mac: '11:22:33:44:55:66',
                    hostname: 'MacBook Pro',
                  ),
                ),
                DeviceTile(
                  device: Device(
                    mac: '22:33:44:55:66:77',
                    hostname: 'PS5',
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('GPS-Tracker'), findsOneWidget);
      expect(find.text('MacBook Pro'), findsOneWidget);
      expect(find.text('PS5'), findsOneWidget);
    });

    testWidgets(
        'MiniBarChartWidget handles NaN and small height without assertion error',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: MiniBarChartWidget(
              height: 16,
              showLabels: true,
              bars: [
                MiniBarDatum(label: 'S', value: double.nan),
                MiniBarDatum(label: 'M', value: 0.5, isHighlighted: true),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(MiniBarChartWidget), findsOneWidget);
    });

    testWidgets('AppErrorBanner and AppSegmentTabs render and handle taps',
        (tester) async {
      int selected = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Column(
                children: [
                  const AppErrorBanner(message: 'Koneksi gagal'),
                  AppSegmentTabs(
                    labels: const ['Tab A', 'Tab B'],
                    selectedIndex: selected,
                    onSelected: (i) => setState(() => selected = i),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Koneksi gagal'), findsOneWidget);
      await tester.tap(find.text('Tab B'));
      await tester.pumpAndSettle();
      expect(selected, 1);
    });

    testWidgets('AppErrorBanner invokes onDismiss when close button tapped',
        (tester) async {
      bool dismissed = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: AppErrorBanner(
              message: 'Err',
              onDismiss: () => dismissed = true,
            ),
          ),
        ),
      );

      expect(find.text('Err'), findsOneWidget);
      await tester.tap(find.byTooltip('Tutup'));
      await tester.pumpAndSettle();
      expect(dismissed, isTrue);
    });
  });
}
