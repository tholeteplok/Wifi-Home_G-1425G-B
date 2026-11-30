/// Preset jadwal pemblokiran aplikasi/layanan AdGuard Home.
enum ServiceSchedulePreset {
  alwaysBlocked,
  weekdaysBlocked,
  weekdaysLimitedHours,
  custom,
}

/// Representasi satu layanan/aplikasi dari AdGuard Home (`/control/blocked_services/all`).
class AdGuardServiceItem {
  final String id;
  final String name;
  final String groupId;

  const AdGuardServiceItem({
    required this.id,
    required this.name,
    this.groupId = 'other',
  });

  factory AdGuardServiceItem.fromJson(Map<String, dynamic> json) {
    return AdGuardServiceItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? json['id'] ?? '').toString(),
      groupId: (json['group_id'] ?? 'other').toString(),
    );
  }
}

/// Model jadwal blokir aplikasi/layanan yang kompatibel langsung dengan
/// schema `blocked_services_schedule` AdGuard Home v0.107 (`time_zone` + `mon`..`sun` dalam ms).
class ServiceBlockSchedule {
  /// Nilai maksimal AdGuard Home dalam 1 hari (23:59 dalam milidetik).
  static const int maxDayMs = 86340000;
  static const List<String> dayKeys = [
    'mon',
    'tue',
    'wed',
    'thu',
    'fri',
    'sat',
    'sun',
  ];
  static const List<String> dayLabelsShort = [
    'Sen',
    'Sel',
    'Rab',
    'Kam',
    'Jum',
    'Sab',
    'Min',
  ];

  /// 7 elemen (Senin..Minggu). `true` berarti hari tersebut dibatasi/diblokir.
  final List<bool> blockedDays;

  /// Jika `true`, pada hari yang bertanda `true` layanan tetap diizinkan hanya pada rentang
  /// [allowedStart]–[allowedEnd] dan diblokir di luar jam tersebut.
  final bool hasAllowedWindow;
  final String allowedStart;
  final String allowedEnd;
  final String timeZone;
  final bool hasMixedDayWindows;

  const ServiceBlockSchedule({
    required this.blockedDays,
    this.hasAllowedWindow = false,
    this.allowedStart = '16:00',
    this.allowedEnd = '20:00',
    this.timeZone = 'Local',
    this.hasMixedDayWindows = false,
  });

  factory ServiceBlockSchedule.alwaysBlocked() {
    return ServiceBlockSchedule(
      blockedDays: List<bool>.filled(7, true),
      hasAllowedWindow: false,
    );
  }

  factory ServiceBlockSchedule.weekdaysBlocked() {
    return const ServiceBlockSchedule(
      blockedDays: [true, true, true, true, true, false, false],
      hasAllowedWindow: false,
    );
  }

  factory ServiceBlockSchedule.weekdaysLimitedHours({
    String allowedStart = '16:00',
    String allowedEnd = '20:00',
  }) {
    return ServiceBlockSchedule(
      blockedDays: const [true, true, true, true, true, false, false],
      hasAllowedWindow: true,
      allowedStart: allowedStart,
      allowedEnd: allowedEnd,
    );
  }

  ServiceBlockSchedule copyWith({
    List<bool>? blockedDays,
    bool? hasAllowedWindow,
    String? allowedStart,
    String? allowedEnd,
    String? timeZone,
    bool? hasMixedDayWindows,
  }) {
    return ServiceBlockSchedule(
      blockedDays: blockedDays ?? List<bool>.from(this.blockedDays),
      hasAllowedWindow: hasAllowedWindow ?? this.hasAllowedWindow,
      allowedStart: allowedStart ?? this.allowedStart,
      allowedEnd: allowedEnd ?? this.allowedEnd,
      timeZone: timeZone ?? this.timeZone,
      hasMixedDayWindows: hasMixedDayWindows ?? this.hasMixedDayWindows,
    );
  }

  ServiceSchedulePreset get preset {
    final allBlocked = blockedDays.length == 7 && blockedDays.every((e) => e);
    final isWeekdaysOnly = blockedDays.length == 7 &&
        blockedDays[0] &&
        blockedDays[1] &&
        blockedDays[2] &&
        blockedDays[3] &&
        blockedDays[4] &&
        !blockedDays[5] &&
        !blockedDays[6];

    if (allBlocked && !hasAllowedWindow) {
      return ServiceSchedulePreset.alwaysBlocked;
    }
    if (isWeekdaysOnly && !hasAllowedWindow) {
      return ServiceSchedulePreset.weekdaysBlocked;
    }
    if (isWeekdaysOnly && hasAllowedWindow) {
      return ServiceSchedulePreset.weekdaysLimitedHours;
    }
    return ServiceSchedulePreset.custom;
  }

  String get summaryIndonesian {
    switch (preset) {
      case ServiceSchedulePreset.alwaysBlocked:
        return 'Diblokir penuh 24 jam setiap hari';
      case ServiceSchedulePreset.weekdaysBlocked:
        return 'Diblokir penuh Senin–Jumat • Bebas Sabtu–Minggu';
      case ServiceSchedulePreset.weekdaysLimitedHours:
        return 'Senin–Jumat hanya boleh $allowedStart–$allowedEnd • Bebas Sabtu–Minggu';
      case ServiceSchedulePreset.custom:
        final active = <String>[];
        for (int i = 0; i < 7 && i < blockedDays.length; i++) {
          if (blockedDays[i]) active.add(dayLabelsShort[i]);
        }
        if (active.isEmpty) {
          return 'Tidak ada hari dibatasi (bebas setiap hari)';
        }
        final daysText = active.join(', ');
        return hasAllowedWindow
            ? '$daysText hanya boleh $allowedStart–$allowedEnd'
            : 'Diblokir penuh pada: $daysText';
    }
  }

  static int _effectiveEndMs(String start, String end) {
    final s = _hmToMs(start);
    final e = _hmToMs(end);
    if (e == 0 && s > 0) return maxDayMs;
    return e.clamp(0, maxDayMs);
  }

  bool get isAllowedWindowValid =>
      !hasAllowedWindow ||
      _hmToMs(allowedStart) < _effectiveEndMs(allowedStart, allowedEnd);

  /// Konversi ke format JSON `schedule` AdGuard Home (`/control/blocked_services/update`).
  /// Di AdGuard Home, rentang `start..end` pada suatu hari adalah **jam jeda (layanan diizinkan)**.
  /// Jika suatu hari tidak dicantumkan, layanan diblokir 24 jam pada hari tersebut.
  Map<String, dynamic> toAdGuardJson() {
    final map = <String, dynamic>{
      'time_zone': timeZone,
    };

    final startMs = _hmToMs(allowedStart);
    final endMs = _effectiveEndMs(allowedStart, allowedEnd);

    for (int i = 0; i < 7 && i < blockedDays.length; i++) {
      final isRestrictedDay = blockedDays[i];
      if (!isRestrictedDay) {
        // Bebas penuh seharian -> pause sepanjang hari (00:00..23:59)
        map[dayKeys[i]] = {'start': 0, 'end': maxDayMs};
      } else if (hasAllowedWindow && startMs < endMs) {
        // Dibatasi, namun boleh diakses hanya pada jam allowedStart..allowedEnd
        map[dayKeys[i]] = {'start': startMs, 'end': endMs};
      }
      // Jika isRestrictedDay && !hasAllowedWindow -> omit key agar terblokir penuh 24 jam
    }
    return map;
  }

  factory ServiceBlockSchedule.fromAdGuardJson(Map<String, dynamic>? json) {
    if (json == null || json.isEmpty) {
      return ServiceBlockSchedule.alwaysBlocked();
    }
    final tz = (json['time_zone'] ?? 'Local').toString();
    final days = List<bool>.filled(7, true);
    bool hasWindow = false;
    bool mixed = false;
    String startStr = '16:00';
    String endStr = '20:00';

    for (int i = 0; i < 7; i++) {
      final entry = json[dayKeys[i]];
      if (entry is Map) {
        final s = (entry['start'] as num?)?.toInt() ?? 0;
        final e = (entry['end'] as num?)?.toInt() ?? 0;
        if (s == 0 && e >= 86280000) {
          // Bebas penuh seharian
          days[i] = false;
        } else if (s < e) {
          days[i] = true;
          final sHm = _msToHm(s);
          final eHm = _msToHm(e);
          if (!hasWindow) {
            hasWindow = true;
            startStr = sHm;
            endStr = eHm;
          } else if (startStr != sHm || endStr != eHm) {
            mixed = true;
          }
        }
      } else {
        days[i] = true;
      }
    }

    return ServiceBlockSchedule(
      blockedDays: days,
      hasAllowedWindow: hasWindow,
      allowedStart: startStr,
      allowedEnd: endStr,
      timeZone: tz,
      hasMixedDayWindows: mixed,
    );
  }

  static int _hmToMs(String hm) {
    final parts = hm.split(':');
    if (parts.length != 2) return 0;
    final h = (int.tryParse(parts[0]) ?? 0).clamp(0, 23);
    final m = (int.tryParse(parts[1]) ?? 0).clamp(0, 59);
    return ((h * 60) + m) * 60000;
  }

  static String _msToHm(int ms) {
    final totalMin = (ms ~/ 60000).clamp(0, 23 * 60 + 59);
    final h = (totalMin ~/ 60).toString().padLeft(2, '0');
    final m = (totalMin % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }
}

/// Gabungan daftar ID layanan diblokir + jadwal + status paket Lunar Client.
class ServiceScheduleConfig {
  final List<String> serviceIds;
  final ServiceBlockSchedule schedule;
  final bool lunarClientBlocked;

  const ServiceScheduleConfig({
    this.serviceIds = const [],
    required this.schedule,
    this.lunarClientBlocked = false,
  });
}
