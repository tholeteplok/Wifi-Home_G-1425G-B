import 'package:flutter/material.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

/// Kumpulan nama ikon terpusat menggunakan Solar Icons.
/// Semua nama diverifikasi langsung terhadap `SolarIcons` di paket `solar_iconkit`.
class AppIcons {
  AppIcons._();

  // Navigasi utama
  static const String home = SolarIcons.home2;
  static const String homeWifi = SolarIcons.homeWiFiAngle;
  static const String devices = SolarIcons.devices;
  static const String wifi = SolarIcons.wiFiRouter;
  static const String controls = SolarIcons.shieldUser;
  static const String hub = SolarIcons.serverSquare;

  // Jaringan & status
  static const String wifiSignal = SolarIcons.wiFiHigh;
  static const String wifiOff = SolarIcons.wiFiOff;
  static const String wifiSettings = SolarIcons.wiFiCog;
  static const String router = SolarIcons.wiFiRouterMinimalistic;
  static const String globe = SolarIcons.globe;
  static const String link = SolarIcons.linkRound;
  static const String cloudOnline = SolarIcons.cloudCheck;
  static const String cloudOffline = SolarIcons.cloudCross;

  // Kecepatan & statistik
  static const String speed = SolarIcons.speedometerMax;
  static const String chart = SolarIcons.chart2;
  static const String graphUp = SolarIcons.graphUp;
  static const String arrowDown = SolarIcons.arrowDown;
  static const String arrowUp = SolarIcons.arrowUp;
  static const String bolt = SolarIcons.bolt;

  // Aksi & kontrol
  static const String pause = SolarIcons.pauseCircle;
  static const String play = SolarIcons.playCircle;
  static const String guest = SolarIcons.usersGroupRounded;
  static const String user = SolarIcons.userRounded;
  static const String userPlus = SolarIcons.userPlusRounded;
  static const String refresh = SolarIcons.refreshCircle;
  static const String restart = SolarIcons.restartCircle;
  static const String qrCode = SolarIcons.qrCode;
  static const String copy = SolarIcons.copy;
  static const String share = SolarIcons.shareCircle;
  static const String edit = SolarIcons.penNewSquare;
  static const String delete = SolarIcons.trashBinTrash;
  static const String add = SolarIcons.addCircle;
  static const String search = SolarIcons.magnifier;
  static const String close = SolarIcons.closeCircle;
  static const String more = SolarIcons.menuDots;
  static const String chevronRight = SolarIcons.altArrowRight;
  static const String check = SolarIcons.checkCircle;
  static const String tuning = SolarIcons.tuning2;

  // Keamanan & parental
  static const String shield = SolarIcons.shield;
  static const String shieldCheck = SolarIcons.shieldCheck;
  static const String shieldWarning = SolarIcons.shieldWarning;
  static const String lock = SolarIcons.lockKeyhole;
  static const String lockOpen = SolarIcons.lockKeyholeUnlocked;
  static const String eye = SolarIcons.eye;
  static const String eyeClosed = SolarIcons.eyeClosed;
  static const String timer = SolarIcons.stopwatch;
  static const String bedtime = SolarIcons.moonSleep;
  static const String clock = SolarIcons.clockCircle;

  // Perangkat & hardware
  static const String smartphone = SolarIcons.smartphone2;
  static const String laptop = SolarIcons.laptop;
  static const String tv = SolarIcons.tv;
  static const String monitor = SolarIcons.monitor;
  static const String tablet = SolarIcons.tablet;
  static const String gamepad = SolarIcons.gamepad;
  static const String cpu = SolarIcons.cpuBolt;
  static const String temperature = SolarIcons.temperature;
  static const String memory = SolarIcons.ssdSquare;
  static const String lanPort = SolarIcons.plugCircle;

  // Tema & UI
  static const String sun = SolarIcons.sun2;
  static const String moon = SolarIcons.moonStars;
  static const String settings = SolarIcons.settings;
  static const String info = SolarIcons.infoCircle;
  static const String warning = SolarIcons.dangerTriangle;
  static const String error = SolarIcons.dangerCircle;
  static const String help = SolarIcons.questionCircle;
  static const String logout = SolarIcons.logout2;
}

/// Widget ikon terpusat aplikasi Home Wi-Fi.
/// Default menggunakan style `SolarIconStyle.lineDuotone` dan mewarisi tema aktif.
class AppIcon extends StatelessWidget {
  final String name;
  final double? size;
  final Color? color;
  final SolarIconStyle style;
  final String? semanticLabel;

  const AppIcon(
    this.name, {
    super.key,
    this.size,
    this.color,
    this.style = SolarIconStyle.lineDuotone,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final resolvedColor =
        color ?? IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurface;
    return SolarIcon(
      name,
      style: style,
      size: size ?? IconTheme.of(context).size ?? 24,
      color: resolvedColor,
      semanticLabel: semanticLabel,
    );
  }
}
