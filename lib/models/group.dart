/// Model grup parental control pada router Nokia G-1425G-B.
///
/// Setara dengan NPCProfileList entry dari parental_control.cgi.
class DeviceGroup {
  /// ID internal di router (field _oid)
  final int oid;

  /// Nama grup (mis. "HomeGroup", "Children", "Anak", "Paused")
  final String name;

  /// Apakah grup ini memiliki akses internet
  final bool hasInternet;

  /// Apakah ini grup rumah utama (HomeGroup = 1)
  final bool isHomeGroup;

  /// Daftar MAC address perangkat dalam grup ini
  final List<String> deviceMacs;

  /// Data mentah perangkat di grup ({oid, mac, ip, active}) untuk aksi move_device_N
  final List<Map<String, dynamic>> rawDevices;

  /// Jadwal tidur (waktu mulai jeda - selesai jeda per hari)
  final GroupSchedule? sleepSchedule;

  /// Filter URL native pada Nokia /parental_control.cgi
  final bool urlFilterEnabled;
  final int blockedUrlCount;
  final List<Map<String, dynamic>> blockedUrls; // [{oid, address}]

  /// Batas durasi harian (menit) dari Companion Service. Null = tidak ada batas.
  final int? dailyLimitMinutes;

  /// Sisa menit hari ini. Null = tidak ada batas / tidak diketahui.
  final int? remainingMinutes;

  const DeviceGroup({
    required this.oid,
    required this.name,
    this.hasInternet = true,
    this.isHomeGroup = false,
    this.deviceMacs = const [],
    this.rawDevices = const [],
    this.sleepSchedule,
    this.urlFilterEnabled = false,
    this.blockedUrlCount = 0,
    this.blockedUrls = const [],
    this.dailyLimitMinutes,
    this.remainingMinutes,
  });

  bool get isPaused => !hasInternet;

  bool isInBedtimeNow([DateTime? now]) =>
      sleepSchedule?.isInBedtimeNow(now) ?? false;

  bool isInternetBlockedNow([DateTime? now]) =>
      isPaused || isInBedtimeNow(now);

  String get displayName {
    switch (name.toLowerCase()) {
      case 'homegroup':
      case 'home':
        return 'Rumah';
      case 'children':
      case 'anak':
        return 'Anak';
      case 'guest':
      case 'tamu':
        return 'Tamu';
      case 'paused':
        return 'Dijeda';
      default:
        return name;
    }
  }
}

/// Jadwal tidur untuk satu grup perangkat.
class GroupSchedule {
  final int? oid; // _oid entri jadwal di router Nokia
  final String startTime; // HH:mm
  final String endTime; // HH:mm
  final List<bool> activeDays; // [Sen, Sel, Rab, Kam, Jum, Sab, Min]
  final bool isEnabled;

  const GroupSchedule({
    this.oid,
    required this.startTime,
    required this.endTime,
    required this.activeDays,
    this.isEnabled = true,
  });

  /// Mengembalikan true jika waktu [now] sedang berada di dalam jendela jadwal tidur.
  /// Mendukung jadwal lintas tengah malam (mis. 20:10 – 05:55).
  bool isInBedtimeNow([DateTime? now]) {
    if (!isEnabled) return false;
    final startMin = _parseMinutes(startTime);
    final endMin = _parseMinutes(endTime);
    if (startMin == null || endMin == null || startMin == endMin) return false;

    final current = now ?? DateTime.now();
    final nowMin = current.hour * 60 + current.minute;
    final todayIdx = (current.weekday - 1) % 7; // 0=Sen .. 6=Min
    final yesterdayIdx = (todayIdx + 6) % 7;

    bool isDayActive(int idx) =>
        activeDays.length > idx ? activeDays[idx] : false;

    if (startMin < endMin) {
      return isDayActive(todayIdx) && nowMin >= startMin && nowMin < endMin;
    }

    // Lintas tengah malam (mis. 20:10 -> 05:55)
    if (nowMin >= startMin) {
      return isDayActive(todayIdx);
    }
    if (nowMin < endMin) {
      return isDayActive(yesterdayIdx);
    }
    return false;
  }

  static int? _parseMinutes(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0].trim());
    final m = int.tryParse(parts[1].trim());
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return null;
    }
    return h * 60 + m;
  }
}
