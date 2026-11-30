import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../core/theme/app_theme.dart';
import '../../data/parental_provider.dart';
import '../../data/router_provider.dart';
import '../../widgets/app_icon.dart';
import '../devices/devices_screen.dart';
import '../parental/parental_screen.dart';
import '../stats/hub_stats_screen.dart';
import '../wifi/wifi_screen.dart';
import 'dashboard_screen.dart';

/// Scaffold utama aplikasi dengan 5 tab navigasi Fiberly + Solar Icons Line-Duotone:
/// - Beranda (Hero Trafik, Aksi Cepat, Speedtest, Perangkat Aktif)
/// - Perangkat (Pengelompokan Profil/Pita & Jeda Perangkat)
/// - Wi-Fi (SSID, Dekripsi Sandi, Guest Slot 2, Smart Wi-Fi)
/// - Kontrol (Hybrid Nokia Native + Companion PC)
/// - Hub (Usage Analytics, Kesehatan Optik/CPU/LAN, Tema, Logout)
class HomeScaffold extends ConsumerStatefulWidget {
  const HomeScaffold({super.key});

  @override
  ConsumerState<HomeScaffold> createState() => _HomeScaffoldState();
}

class _HomeScaffoldState extends ConsumerState<HomeScaffold> {
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(routerStateProvider.notifier).refresh();
      ref.read(parentalStateProvider.notifier).refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: [
          DashboardScreen(
            onNavigateToDevices: () => setState(() => _currentIndex = 1),
            onNavigateToWifi: () => setState(() => _currentIndex = 2),
            onNavigateToControls: () => setState(() => _currentIndex = 3),
            onNavigateToHub: () => setState(() => _currentIndex = 4),
          ),
          const DevicesScreen(),
          const WifiScreen(),
          const ParentalScreen(),
          HubStatsScreen(isActive: _currentIndex == 4),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: c.border, width: 1)),
        ),
        child: NavigationBar(
          selectedIndex: _currentIndex,
          onDestinationSelected: (index) => setState(() => _currentIndex = index),
          destinations: [
            NavigationDestination(
              icon: AppIcon(AppIcons.home, color: c.textSecondary, size: 22),
              selectedIcon: AppIcon(
                AppIcons.home,
                style: SolarIconStyle.boldDuotone,
                color: c.primary,
                size: 22,
              ),
              label: 'Beranda',
            ),
            NavigationDestination(
              icon: AppIcon(AppIcons.devices, color: c.textSecondary, size: 22),
              selectedIcon: AppIcon(
                AppIcons.devices,
                style: SolarIconStyle.boldDuotone,
                color: c.primary,
                size: 22,
              ),
              label: 'Perangkat',
            ),
            NavigationDestination(
              icon: AppIcon(AppIcons.wifiSignal, color: c.textSecondary, size: 22),
              selectedIcon: AppIcon(
                AppIcons.wifiSignal,
                style: SolarIconStyle.boldDuotone,
                color: c.primary,
                size: 22,
              ),
              label: 'Wi-Fi',
            ),
            NavigationDestination(
              icon: AppIcon(AppIcons.controls, color: c.textSecondary, size: 22),
              selectedIcon: AppIcon(
                AppIcons.controls,
                style: SolarIconStyle.boldDuotone,
                color: c.primary,
                size: 22,
              ),
              label: 'Kontrol',
            ),
            NavigationDestination(
              icon: AppIcon(AppIcons.hub, color: c.textSecondary, size: 22),
              selectedIcon: AppIcon(
                AppIcons.hub,
                style: SolarIconStyle.boldDuotone,
                color: c.primary,
                size: 22,
              ),
              label: 'Hub',
            ),
          ],
        ),
      ),
    );
  }
}
