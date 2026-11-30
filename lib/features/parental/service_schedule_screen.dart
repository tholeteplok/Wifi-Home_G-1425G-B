import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../data/parental_provider.dart';
import '../../data/router_provider.dart';
import '../../models/device.dart';
import '../../models/service_schedule.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/device_tile.dart';
import '../../widgets/status_card.dart';

/// Layar Jadwal Blokir Aplikasi & Layanan (Senin–Jumat / Jam Main / 24 Jam)
/// terhubung langsung ke API native AdGuard Home (`AppConstants.companionLanHost:3000`).
/// Mendukung cakupan Global maupun Per Perangkat serta Paket Lunar Client.
class ServiceScheduleScreen extends ConsumerStatefulWidget {
  final Device? initialDevice;

  const ServiceScheduleScreen({super.key, this.initialDevice});

  @override
  ConsumerState<ServiceScheduleScreen> createState() =>
      _ServiceScheduleScreenState();
}

class _ServiceScheduleScreenState extends ConsumerState<ServiceScheduleScreen> {
  static const List<AdGuardServiceItem> _builtinPopularServices = [
    AdGuardServiceItem(id: 'minecraft', name: 'Minecraft', groupId: 'gaming'),
    AdGuardServiceItem(id: 'roblox', name: 'Roblox', groupId: 'gaming'),
    AdGuardServiceItem(id: 'youtube', name: 'YouTube', groupId: 'streaming'),
    AdGuardServiceItem(id: 'tiktok', name: 'TikTok', groupId: 'social_network'),
    AdGuardServiceItem(
      id: 'instagram',
      name: 'Instagram',
      groupId: 'social_network',
    ),
    AdGuardServiceItem(id: 'netflix', name: 'Netflix', groupId: 'streaming'),
    AdGuardServiceItem(
      id: 'facebook',
      name: 'Facebook',
      groupId: 'social_network',
    ),
    AdGuardServiceItem(
      id: 'twitter',
      name: 'X (formerly Twitter)',
      groupId: 'social_network',
    ),
    AdGuardServiceItem(id: 'discord', name: 'Discord', groupId: 'messaging'),
    AdGuardServiceItem(id: 'whatsapp', name: 'WhatsApp', groupId: 'messaging'),
    AdGuardServiceItem(
      id: 'telegram',
      name: 'Telegram (Web)',
      groupId: 'messaging',
    ),
    AdGuardServiceItem(id: 'spotify', name: 'Spotify', groupId: 'streaming'),
    AdGuardServiceItem(id: 'shopee', name: 'Shopee', groupId: 'shopping'),
    AdGuardServiceItem(id: 'steam', name: 'Steam', groupId: 'gaming'),
    AdGuardServiceItem(id: 'epic_games', name: 'Epic Games', groupId: 'gaming'),
    AdGuardServiceItem(id: 'valorant', name: 'Valorant', groupId: 'gaming'),
  ];

  static const Set<String> _popularIds = {
    'minecraft',
    'roblox',
    'youtube',
    'tiktok',
    'instagram',
    'netflix',
    'facebook',
    'twitter',
    'discord',
    'whatsapp',
    'telegram',
    'spotify',
    'shopee',
    'steam',
    'epic_games',
    'valorant',
  };

  Device? _selectedDevice;
  String? _selectedDeviceIp;
  List<AdGuardServiceItem> _allServices = _builtinPopularServices;
  Set<String> _selectedServiceIds = {};
  ServiceBlockSchedule _schedule = ServiceBlockSchedule.weekdaysBlocked();
  bool _lunarClientBlocked = false;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _showAllServices = false;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _selectedDevice = widget.initialDevice;
    final ip = widget.initialDevice?.ip?.trim();
    _selectedDeviceIp = (ip != null && ip.isNotEmpty) ? ip : null;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadData());
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final notifier = ref.read(parentalStateProvider.notifier);

    final results = await Future.wait<dynamic>([
      notifier.loadAllAdGuardServices(),
      notifier.loadServiceSchedule(
        clientIp: _selectedDeviceIp,
        clientMac: _selectedDevice?.mac,
      ),
    ]);

    if (!mounted) return;
    final services = results[0] as List<AdGuardServiceItem>;
    final config = results[1] as ServiceScheduleConfig?;

    setState(() {
      if (services.isNotEmpty) {
        _allServices = services;
      }
      if (config != null) {
        _selectedServiceIds = Set<String>.from(config.serviceIds);
        _schedule = config.schedule;
        _lunarClientBlocked = config.lunarClientBlocked;
      }
      _isLoading = false;
    });
  }

  Future<void> _switchTarget(Device? dev) async {
    final ip = dev?.ip?.trim();
    setState(() {
      _selectedDevice = dev;
      _selectedDeviceIp = (ip != null && ip.isNotEmpty) ? ip : null;
      _isLoading = true;
    });

    final cfg = await ref.read(parentalStateProvider.notifier).loadServiceSchedule(
          clientIp: _selectedDeviceIp,
          clientMac: _selectedDevice?.mac,
        );
    if (!mounted) return;
    setState(() {
      if (cfg != null) {
        _selectedServiceIds = Set<String>.from(cfg.serviceIds);
        _schedule = cfg.schedule;
        _lunarClientBlocked = cfg.lunarClientBlocked;
      } else {
        _selectedServiceIds = {};
        _schedule = ServiceBlockSchedule.weekdaysBlocked();
        _lunarClientBlocked = false;
      }
      _isLoading = false;
    });
  }

  Future<void> _saveSchedule() async {
    if (!_schedule.isAllowedWindowValid) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Jam selesai harus lebih besar dari jam mulai (jadwal lintas tengah malam belum didukung AdGuard Home).',
            ),
          ),
        );
      return;
    }
    setState(() => _isSaving = true);
    final notifier = ref.read(parentalStateProvider.notifier);
    final ok = await notifier.saveServiceSchedule(
      device: _selectedDevice,
      serviceIds: _selectedServiceIds.toList(),
      schedule: _schedule,
    );
    if (!mounted) return;
    setState(() => _isSaving = false);

    final scopeName = _selectedDevice != null
        ? _selectedDevice!.displayName
        : 'Global (Semua Perangkat)';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Jadwal blokir $scopeName tersimpan di AdGuard Home (${_selectedServiceIds.length} aplikasi).'
                : (ref.read(parentalStateProvider).errorMessage ??
                    'Gagal menyimpan jadwal ke AdGuard Home.'),
          ),
        ),
      );
  }

  TimeOfDay _parseHm(String hm) {
    final parts = hm.split(':');
    final h = int.tryParse(parts[0]) ?? 16;
    final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
    return TimeOfDay(hour: h.clamp(0, 23), minute: m.clamp(0, 59));
  }

  Future<void> _pickTime({required bool isStart}) async {
    final initial = _parseHm(isStart ? _schedule.allowedStart : _schedule.allowedEnd);
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked == null || !mounted) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    setState(() {
      _schedule = isStart
          ? _schedule.copyWith(allowedStart: formatted)
          : _schedule.copyWith(allowedEnd: formatted);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final routerState = ref.watch(routerStateProvider);
    final parentalNotifier = ref.read(parentalStateProvider.notifier);

    final selectableDevices = <Device>[];
    final seenIps = <String>{};
    if (widget.initialDevice != null &&
        (widget.initialDevice!.ip?.trim().isNotEmpty ?? false)) {
      final ip = widget.initialDevice!.ip!.trim();
      seenIps.add(ip);
      selectableDevices.add(widget.initialDevice!);
    }
    for (final d in routerState.devices) {
      final ip = d.ip?.trim();
      if (ip != null && ip.isNotEmpty && seenIps.add(ip)) {
        selectableDevices.add(d);
      }
    }

    final q = _searchQuery.trim().toLowerCase();
    final filteredServices = _allServices.where((s) {
      if (q.isEmpty) return true;
      return s.name.toLowerCase().contains(q) || s.id.toLowerCase().contains(q);
    }).toList();

    // Urutkan agar layanan populer & yang sedang dipilih muncul di atas
    filteredServices.sort((a, b) {
      final aSel = _selectedServiceIds.contains(a.id) ? 0 : 1;
      final bSel = _selectedServiceIds.contains(b.id) ? 0 : 1;
      if (aSel != bSel) return aSel.compareTo(bSel);
      final aPop = _popularIds.contains(a.id) ? 0 : 1;
      final bPop = _popularIds.contains(b.id) ? 0 : 1;
      if (aPop != bPop) return aPop.compareTo(bPop);
      return a.name.compareTo(b.name);
    });

    final subtitle = _selectedDevice != null && _selectedDeviceIp != null
        ? 'Perangkat: ${_selectedDevice!.displayName} ($_selectedDeviceIp)'
        : 'Semua Perangkat (Global)';

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppTopBar(
        title: 'Jadwal Blokir Aplikasi',
        subtitle: subtitle,
        isLoading: _isLoading || _isSaving,
        onRefresh: _loadData,
      ),
      body: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadData,
              color: c.primary,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(top: 6, bottom: 24),
                children: [
                  // 1. Chip Target: Global vs Per Perangkat
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Row(
                      children: [
                        _buildChip(
                          context,
                          label: 'Semua Perangkat (Global)',
                          isSelected: _selectedDeviceIp == null,
                          onTap: () => _switchTarget(null),
                        ),
                        ...selectableDevices.map((dev) {
                          final ip = dev.ip!.trim();
                          return Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: _buildChip(
                              context,
                              label: '${dev.displayName} ($ip)',
                              isSelected: _selectedDeviceIp == ip,
                              onTap: () => _switchTarget(dev),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),

                  // 2. Pengaturan Hari & Jam Jadwal
                  const SectionHeader(title: 'Atur Hari & Jam Blokir'),
                  StatusCard(
                    leading: Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: c.purple.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: AppIcon(AppIcons.clock, color: c.purple, size: 20),
                    ),
                    title: 'Pola Jadwal Aktif',
                    subtitle: _schedule.summaryIndonesian,
                    content: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Divider(height: 18),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _buildChip(
                              context,
                              label: 'Senin–Jumat Diblokir',
                              isSelected: _schedule.preset ==
                                  ServiceSchedulePreset.weekdaysBlocked,
                              onTap: () => setState(() {
                                _schedule =
                                    ServiceBlockSchedule.weekdaysBlocked();
                              }),
                            ),
                            _buildChip(
                              context,
                              label: 'Jam Main Senin–Jumat',
                              isSelected: _schedule.preset ==
                                  ServiceSchedulePreset.weekdaysLimitedHours,
                              onTap: () => setState(() {
                                _schedule =
                                    ServiceBlockSchedule.weekdaysLimitedHours(
                                  allowedStart: _schedule.allowedStart,
                                  allowedEnd: _schedule.allowedEnd,
                                );
                              }),
                            ),
                            _buildChip(
                              context,
                              label: 'Selalu (24 Jam)',
                              isSelected: _schedule.preset ==
                                  ServiceSchedulePreset.alwaysBlocked,
                              onTap: () => setState(() {
                                _schedule =
                                    ServiceBlockSchedule.alwaysBlocked();
                              }),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Hari yang Dibatasi (ketuk untuk ubah):',
                          style: AppTheme.bodySmallOf(context),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: List.generate(7, (i) {
                            final active = _schedule.blockedDays[i];
                            return Expanded(
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 2),
                                child: InkWell(
                                  onTap: () {
                                    setState(() {
                                      final next = List<bool>.from(
                                        _schedule.blockedDays,
                                      );
                                      next[i] = !next[i];
                                      _schedule = _schedule.copyWith(
                                        blockedDays: next,
                                      );
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 8),
                                    decoration: BoxDecoration(
                                      color: active
                                          ? c.purple.withValues(alpha: 0.16)
                                          : c.surfaceVariant,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: active ? c.purple : c.border,
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      ServiceBlockSchedule.dayLabelsShort[i],
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: active
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color:
                                            active ? c.purple : c.textSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                        const SizedBox(height: 12),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Izinkan akses di jam tertentu saja',
                            style: AppTheme.bodyMediumOf(context)
                                .copyWith(color: c.textPrimary),
                          ),
                          subtitle: Text(
                            'Di luar jam izin pada hari aktif, aplikasi otomatis terblokir.',
                            style: AppTheme.bodySmallOf(context),
                          ),
                          value: _schedule.hasAllowedWindow,
                          onChanged: (v) => setState(() {
                            _schedule = _schedule.copyWith(hasAllowedWindow: v);
                          }),
                        ),
                        if (_schedule.hasAllowedWindow) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: _buildTimeTile(
                                  context,
                                  label: 'Mulai Boleh',
                                  time: _schedule.allowedStart,
                                  onTap: () => _pickTime(isStart: true),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _buildTimeTile(
                                  context,
                                  label: 'Batas Selesai',
                                  time: _schedule.allowedEnd,
                                  onTap: () => _pickTime(isStart: false),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),

                  // 3. Paket Tambahan Lunar Client & Server Kustom
                  const SectionHeader(title: 'Proteksi Game & Lunar Client'),
                  StatusCard(
                    leading: Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: (_lunarClientBlocked ? c.danger : c.primary)
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: AppIcon(
                        AppIcons.gamepad,
                        color: _lunarClientBlocked ? c.danger : c.primary,
                        size: 20,
                      ),
                    ),
                    title: 'Blokir Domain Lunar Client',
                    subtitle:
                        'Blokir lunarclient.com, lunarclient.gg & moonsworth.com. Centang "Minecraft" di bawah untuk memblokir autentikasi server kustom premium.',
                    trailing: Switch(
                      value: _lunarClientBlocked,
                      onChanged: (val) async {
                        setState(() => _lunarClientBlocked = val);
                        final ok =
                            await parentalNotifier.toggleLunarClientPack(
                          enable: val,
                          clientIp: _selectedDeviceIp,
                        );
                        if (!ok && mounted && context.mounted) {
                          setState(() => _lunarClientBlocked = !val);
                          final err = ref.read(parentalStateProvider).errorMessage;
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(
                                content: Text(
                                  err ??
                                      'Gagal mengubah blokir Lunar Client di AdGuard Home.',
                                ),
                              ),
                            );
                        }
                      },
                    ),
                  ),

                  // 4. Pilih Aplikasi / Layanan (139+ Layanan AdGuard)
                  SectionHeader(
                    title:
                        'Pilih Aplikasi Dibatasi (${_selectedServiceIds.length} dipilih)',
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                    child: TextField(
                      decoration: InputDecoration(
                        hintText:
                            'Cari dari ${_allServices.length} aplikasi (Minecraft, Roblox, YouTube...) ',
                        prefixIcon: Padding(
                          padding: const EdgeInsets.all(12),
                          child: AppIcon(
                            AppIcons.search,
                            size: 18,
                            color: c.textSecondary,
                          ),
                        ),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: AppIcon(
                                  AppIcons.close,
                                  size: 18,
                                  color: c.textSecondary,
                                ),
                                onPressed: () =>
                                    setState(() => _searchQuery = ''),
                              )
                            : null,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                      ),
                      onChanged: (v) => setState(() => _searchQuery = v),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Builder(
                      builder: (context) {
                        final showAll =
                            _searchQuery.trim().isNotEmpty || _showAllServices;
                        final visibleServices = showAll
                            ? filteredServices
                            : filteredServices.take(60).toList();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: visibleServices.map((svc) {
                                final isSel =
                                    _selectedServiceIds.contains(svc.id);
                                return FilterChip(
                                  label: Text(svc.name),
                                  selected: isSel,
                                  onSelected: (selected) {
                                    setState(() {
                                      if (selected) {
                                        _selectedServiceIds.add(svc.id);
                                      } else {
                                        _selectedServiceIds.remove(svc.id);
                                      }
                                    });
                                  },
                                  selectedColor:
                                      c.danger.withValues(alpha: 0.14),
                                  checkmarkColor: c.danger,
                                  side: BorderSide(
                                    color: isSel
                                        ? c.danger.withValues(alpha: 0.45)
                                        : c.border,
                                  ),
                                  labelStyle: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: isSel
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: isSel ? c.danger : c.textPrimary,
                                  ),
                                );
                              }).toList(),
                            ),
                            if (!showAll && filteredServices.length > 60)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: TextButton(
                                  onPressed: () =>
                                      setState(() => _showAllServices = true),
                                  child: Text(
                                    'Tampilkan semua (${filteredServices.length} aplikasi)',
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Tombol Simpan Bawah
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            decoration: BoxDecoration(
              color: c.surface,
              border: Border(top: BorderSide(color: c.border)),
            ),
            child: SafeArea(
              top: false,
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _isSaving ? null : _saveSchedule,
                  icon: AppIcon(
                    AppIcons.shieldCheck,
                    size: 18,
                    color: Colors.white,
                  ),
                  label: Text(
                    _isSaving
                        ? 'Menyimpan ke AdGuard Home...'
                        : 'Simpan Jadwal ke AdGuard Home',
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChip(
    BuildContext context, {
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final c = context.appColors;
    return FilterChip(
      label: Text(label),
      selected: isSelected,
      showCheckmark: false,
      onSelected: (_) => onTap(),
      selectedColor: c.primary.withValues(alpha: 0.14),
      side: BorderSide(
        color: isSelected ? c.primary.withValues(alpha: 0.45) : c.border,
      ),
      labelStyle: TextStyle(
        color: isSelected ? c.primary : c.textSecondary,
        fontSize: 12,
        fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
      ),
    );
  }

  Widget _buildTimeTile(
    BuildContext context, {
    required String label,
    required String time,
    required VoidCallback onTap,
  }) {
    final c = context.appColors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: c.surfaceVariant,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppTheme.bodySmallOf(context)),
            const SizedBox(height: 2),
            Text(
              time,
              style: AppTheme.headingMediumOf(context).copyWith(fontSize: 17),
            ),
          ],
        ),
      ),
    );
  }
}
