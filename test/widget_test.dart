import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hifi_app/app.dart';
import 'package:hifi_app/core/theme/theme_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('App smoke test renders light and dark themes cleanly',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(
      const ProviderScope(
        child: HifiApp(),
      ),
    );
    await tester.pump();

    expect(find.text('Home Wi-Fi'), findsOneWidget);
    expect(find.text('Masuk'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    await tester.runAsync(() async {
      await container
          .read(themeModeProvider.notifier)
          .setThemeMode(ThemeMode.dark);
    });
    await tester.pump();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);
    expect(find.text('Home Wi-Fi'), findsOneWidget);
  });
}
