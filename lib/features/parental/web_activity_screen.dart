import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../data/parental_provider.dart';
import '../../data/router_provider.dart';
import '../../models/device.dart';
import '../../models/group.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/confirm_dialog.dart';
import '../../widgets/device_tile.dart';
import '../../widgets/status_card.dart';
import 'service_schedule_screen.dart';

/// Layar Pemantauan Laman Web & Aplikasi yang Dibuka (Global & Per Perangkat)
/// terintegrasi langsung dengan Daftar Blokir Link Router Nokia G-1425G-B.
class WebActivityScreen extends ConsumerStatefulWidget {
  final Device? initialDevice;

  const WebActivityScreen({super.key, this.initialDevice});

  @override
  ConsumerState<WebActivityScreen> createState() => _WebActivityScreenState();
}

class _WebActivityScreenState extends ConsumerState<WebActivityScreen> {
  Device? _selectedDevice;
  String? _selectedDeviceIp;
  String _searchQuery = '';

  static const Map<String, String> _appDomainMap = {
    'youtube': 'youtube.com',
    'tiktok': 'tiktok.com',
    'instagram': 'instagram.com',
    'whatsapp': 'whatsapp.com',
    'facebook': 'facebook.com',
    'x / twitter': 'x.com',
    'twitter': 'x.com',
    'netflix': 'netflix.com',
    'spotify': 'spotify.com',
    'roblox': 'roblox.com',
    'free fire': 'garena.com',
    'garena': 'garena.com',
    'mobile legends': 'mobilelegends.com',
    'shopee': 'shopee.co.id',
    'tokopedia': 'tokopedia.com',
    'google': 'google.com',
  };

  @override
  void initState() {
    super.initState();
    _selectedDevice = widget.initialDevice;
    final ip = widget.initialDevice?.ip?.trim();
    _selectedDeviceIp = (ip != null && ip.isNotEmpty) ? ip : null;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref
          .read(parentalStateProvider.notifier)
          .fetchDnsActivity(clientIp: _selectedDeviceIp);
    });
  }

  String? _primaryDomainForApp(String appName) {
    final lower = appName.toLowerCase();
    for (final entry in _appDomainMap.entries) {
      if (lower.contains(entry.key)) return entry.value;
    }
    return null;
  }

  String _formatUpdatedTime(DateTime? dt) {
    if (dt == null) return 'Belum ada data';
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return 'Diperbarui $hh:$mm';
  }

  String? _suggestRootDomain(String domain) {
    final clean = ParentalDashboardState.normalizeDomain(domain);
    final parts = clean.split('.');
    if (parts.length <= 2) return null;
    // Tangani TLD dua tingkat umum (.co.id, .or.id, .ac.id, .co.uk)
    const twoLevelSuffixes = {'co.id', 'or.id', 'ac.id', 'sch.id', 'co.uk'};
    final lastTwo = '${parts[parts.length - 2]}.${parts.last}';
    if (twoLevelSuffixes.contains(lastTwo) && parts.length >= 3) {
      final root = '${parts[parts.length - 3]}.$lastTwo';
      return root == clean ? null : root;
    }
    final root = lastTwo;
    return root == clean ? null : root;
  }

  Future<void> _refreshCurrentScope() async {
    final notifier = ref.read(parentalStateProvider.notifier);
    await Future.wait([
      notifier.fetchDnsActivity(clientIp: _selectedDeviceIp),
      notifier.refresh(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final parentalState = ref.watch(parentalStateProvider);
    final parentalNotifier = ref.read(parentalStateProvider.notifier);
    final routerState = ref.watch(routerStateProvider);

    // Kumpulkan daftar perangkat dengan IP valid untuk chip filter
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

    final DnsActivitySnapshot activeSnap = _selectedDeviceIp == null
        ? DnsActivitySnapshot(
            topApps: parentalState.dnsTopApps,
            topDomains: parentalState.dnsTopDomains,
            updatedAt: parentalState.dnsUpdatedAt,
          )
        : (parentalState.deviceDnsActivity[_selectedDeviceIp!] ??
            const DnsActivitySnapshot());

    final q = _searchQuery.trim().toLowerCase();
    final filteredApps = activeSnap.topApps.where((app) {
      if (q.isEmpty) return true;
      final name = (app['name'] ?? '').toString().toLowerCase();
      final type = (app['type'] ?? '').toString().toLowerCase();
      return name.contains(q) || type.contains(q);
    }).toList();

    final filteredDomains = activeSnap.topDomains.where((dom) {
      if (q.isEmpty) return true;
      final domain = (dom['domain'] ?? dom['name'] ?? '')
          .toString()
          .toLowerCase();
      return domain.contains(q);
    }).toList();

    final maxAppCount = filteredApps.fold<int>(1, (maxVal, item) {
      final cnt = _asInt(item['count']);
      return cnt > maxVal ? cnt : maxVal;
    });

    final subtitle = _selectedDevice != null && _selectedDeviceIp != null
        ? 'Perangkat: ${_selectedDevice!.displayName} ($_selectedDeviceIp)'
        : 'Semua Perangkat (Global)';

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppTopBar(
        title: 'Pantau Web & Aplikasi',
        subtitle: subtitle,
        isLoading: parentalState.isDnsLoading || parentalState.isLoading,
        onRefresh: _refreshCurrentScope,
        extraActions: [
          IconButton(
            icon: AppIcon(AppIcons.clock, color: c.textPrimary, size: 22),
            tooltip: 'Jadwal Blokir Aplikasi',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    ServiceScheduleScreen(initialDevice: _selectedDevice),
              ),
            ),
          ),
          IconButton(
            icon: AppIcon(AppIcons.add, color: c.textPrimary, size: 22),
            tooltip: 'Blokir Link Manual',
            onPressed: () => _showBlockDomainSheet(context, initialDomain: ''),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshCurrentScope,
        color: c.primary,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: 6, bottom: 32),
          children: [
            // 1. Chip Pemilih Cakupan: Global vs Per Perangkat
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                children: [
                  _buildScopeChip(
                    context,
                    label: 'Semua Perangkat (Global)',
                    isSelected: _selectedDeviceIp == null,
                    onTap: () {
                      setState(() {
                        _selectedDevice = null;
                        _selectedDeviceIp = null;
                      });
                      parentalNotifier.fetchDnsActivity(clientIp: null);
                    },
                  ),
                  ...selectableDevices.map((dev) {
                    final ip = dev.ip!.trim();
                    final selected = _selectedDeviceIp == ip;
                    return Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: _buildScopeChip(
                        context,
                        label: '${dev.displayName} ($ip)',
                        isSelected: selected,
                        onTap: () {
                          setState(() {
                            _selectedDevice = dev;
                            _selectedDeviceIp = ip;
                          });
                          parentalNotifier.fetchDnsActivity(clientIp: ip);
                        },
                      ),
                    );
                  }),
                ],
              ),
            ),

            // 2. Status Sumber Data (Live AdGuard Home vs Cache Offline)
            StatusCard(
              backgroundColor: parentalState.isServiceOnline
                  ? c.online.withValues(alpha: 0.08)
                  : c.surfaceVariant,
              border: BorderSide(
                color: parentalState.isServiceOnline
                    ? c.online.withValues(alpha: 0.3)
                    : c.border,
              ),
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: (parentalState.isServiceOnline ? c.online : c.warning)
                      .withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: AppIcon(
                  parentalState.isServiceOnline
                      ? AppIcons.cloudOnline
                      : AppIcons.cloudOffline,
                  color: parentalState.isServiceOnline ? c.online : c.warning,
                  size: 20,
                ),
              ),
              title: parentalState.isServiceOnline
                  ? 'Pemantauan Live AdGuard Home'
                  : 'Mode Cache Riwayat Terakhir',
              subtitle: parentalState.isServiceOnline
                  ? '${_formatUpdatedTime(activeSnap.updatedAt)} • Ketuk domain untuk blokir ke router'
                  : '${_formatUpdatedTime(activeSnap.updatedAt)} • PC rumah offline, blokir ke router tetap aktif',
              trailing: TextButton(
                onPressed: () =>
                    _showBlockDomainSheet(context, initialDomain: ''),
                child: const Text('+ Blokir Link'),
              ),
            ),

            // 2B. Sensor DNS Router Nokia -> AdGuard Home
            _buildRouterDnsSensorCard(context, parentalState, parentalNotifier),

            // 3. Kolom Pencarian
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
              child: TextField(
                decoration: InputDecoration(
                  hintText: 'Cari aplikasi atau domain yang dikunjungi...',
                  prefixIcon: Padding(
                    padding: const EdgeInsets.all(12),
                    child:
                        AppIcon(AppIcons.search, size: 18, color: c.textSecondary),
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: AppIcon(
                            AppIcons.close,
                            size: 18,
                            color: c.textSecondary,
                          ),
                          onPressed: () => setState(() => _searchQuery = ''),
                        )
                      : null,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
                onChanged: (v) => setState(() => _searchQuery = v),
              ),
            ),

            // 4. Seksi Aplikasi yang Dibuka
            SectionHeader(
              title: 'Aplikasi yang Dibuka (${filteredApps.length})',
            ),
            if (filteredApps.isEmpty)
              StatusCard(
                leading:
                    AppIcon(AppIcons.bolt, color: c.textSecondary, size: 20),
                title: 'Belum ada aplikasi terdeteksi',
                subtitle: _selectedDeviceIp != null
                    ? 'Belum ada log DNS aplikasi untuk IP $_selectedDeviceIp.'
                    : 'Aktivitas aplikasi akan tampil otomatis setelah log AdGuard Home tersedia.',
              )
            else
              ...filteredApps.map((app) {
                final name = app['name']?.toString() ?? 'Aplikasi';
                final type = app['type']?.toString() ?? 'App';
                final count = _asInt(app['count']);
                final ratio = (count / maxAppCount).clamp(0.06, 1.0);
                final mappedDomain = _primaryDomainForApp(name);
                final blockedGroups = mappedDomain != null
                    ? parentalState.blockedGroupsForDomain(mappedDomain)
                    : const <DeviceGroup>[];
                final isBlocked = blockedGroups.isNotEmpty;

                return StatusCard(
                  leading: Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: (isBlocked ? c.danger : c.primary)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: AppIcon(
                      AppIcons.bolt,
                      color: isBlocked ? c.danger : c.primary,
                      size: 20,
                    ),
                  ),
                  title: name,
                  subtitle: '$type • $count kueri DNS',
                  trailing: mappedDomain == null
                      ? null
                      : (isBlocked
                          ? InkWell(
                              onTap: () => _showBlockDomainSheet(
                                context,
                                initialDomain: mappedDomain,
                              ),
                              borderRadius: BorderRadius.circular(10),
                              child: StatusBadge(
                                label: 'DIBLOKIR',
                                color: c.danger,
                              ),
                            )
                          : OutlinedButton(
                              onPressed: () => _showBlockDomainSheet(
                                context,
                                initialDomain: mappedDomain,
                              ),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 34),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 12),
                              ),
                              child: const Text('Blokir'),
                            )),
                  content: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 5,
                        backgroundColor: c.surfaceVariant,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          isBlocked ? c.danger : c.primary,
                        ),
                      ),
                    ),
                  ),
                );
              }),

            // 5. Seksi Laman Web / Domain Dikunjungi
            SectionHeader(
              title: 'Laman Web & Domain Dikunjungi (${filteredDomains.length})',
              actionLabel: '+ Blokir Link',
              onActionTap: () =>
                  _showBlockDomainSheet(context, initialDomain: ''),
            ),
            if (filteredDomains.isEmpty)
              StatusCard(
                leading:
                    AppIcon(AppIcons.globe, color: c.textSecondary, size: 20),
                title: 'Belum ada laman kunjungan tercatat',
                subtitle: _selectedDeviceIp != null
                    ? 'Tidak ada domain DNS terbaru untuk perangkat ini.'
                    : 'Nyalakan PC rumah (${AppConstants.companionDisplayHost}) atau tarik ke bawah untuk menyegarkan.',
              )
            else
              ...filteredDomains.map((dom) {
                final domain =
                    (dom['domain'] ?? dom['name'] ?? 'Domain').toString();
                final count = _asInt(dom['count']);
                final blockedGroups =
                    parentalState.blockedGroupsForDomain(domain);
                final isBlockedInRouter = blockedGroups.isNotEmpty;
                final isBlockedInAgh =
                    parentalState.isDomainBlockedInAdGuard(domain) ||
                        dom['blockedByAdGuard'] == true;
                final isBlocked = isBlockedInRouter || isBlockedInAgh;
                final lastSeen = _formatIsoTime(dom['lastSeen']?.toString());

                final statusParts = <String>[
                  '$count× diakses',
                  if (lastSeen != null) 'Terakhir $lastSeen',
                  if (isBlockedInRouter)
                    'Router: ${blockedGroups.map((g) => g.displayName).join(', ')}',
                  if (isBlockedInAgh) 'AdGuard DNS',
                ];

                return StatusCard(
                  onTap: () =>
                      _showBlockDomainSheet(context, initialDomain: domain),
                  leading: Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: (isBlocked ? c.danger : c.accent)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: AppIcon(
                      isBlocked ? AppIcons.shieldWarning : AppIcons.globe,
                      color: isBlocked ? c.danger : c.accent,
                      size: 19,
                    ),
                  ),
                  title: domain,
                  subtitle: statusParts.join(' • '),
                  trailing: isBlocked
                      ? StatusBadge(label: 'DIBLOKIR', color: c.danger)
                      : ElevatedButton(
                          onPressed: () => _showBlockDomainSheet(
                            context,
                            initialDomain: domain,
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: c.warning,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(0, 34),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: const Text('Blokir'),
                        ),
                );
              }),

            // 6. Seksi Daftar Blokir Link Aktif di Router & AdGuard DNS
            SectionHeader(
              title:
                  'Daftar Link Diblokir (${parentalState.totalBlockedUrls + parentalState.adGuardBlockedDomains.length})',
            ),
            if (parentalState.totalBlockedUrls == 0 &&
                parentalState.adGuardBlockedDomains.isEmpty)
              StatusCard(
                leading:
                    AppIcon(AppIcons.shieldCheck, color: c.textSecondary, size: 20),
                title: 'Daftar blokir link masih kosong',
                subtitle:
                    'Ketuk tombol "Blokir" pada domain di atas atau "+ Blokir Link" untuk menambahkan aturan ke Router Nokia & AdGuard DNS.',
              )
            else
              ..._buildAllBlockedRulesCards(context, parentalState, parentalNotifier),
          ],
        ),
      ),
    );
  }

  Widget _buildRouterDnsSensorCard(
    BuildContext context,
    ParentalDashboardState state,
    ParentalStateNotifier notifier,
  ) {
    final c = context.appColors;
    final isAdGuardDns = state.isRouterDnsPointingToAdGuard;
    final currentDns = state.routerPrimaryDns ?? AppConstants.defaultRouterIp;
    final secDns = state.routerSecondaryDns ?? '--';
    final isSealed = isAdGuardDns &&
        state.routerSecondaryDns == AppConstants.companionLanHost;

    return StatusCard(
      backgroundColor: isSealed
          ? c.primary.withValues(alpha: 0.08)
          : c.warning.withValues(alpha: 0.08),
      border: BorderSide(
        color: isSealed
            ? c.primary.withValues(alpha: 0.28)
            : c.warning.withValues(alpha: 0.35),
      ),
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: (isSealed ? c.primary : c.warning).withValues(alpha: 0.14),
          shape: BoxShape.circle,
        ),
        child: AppIcon(
          AppIcons.router,
          color: isSealed ? c.primary : c.warning,
          size: 20,
        ),
      ),
      title: isSealed
          ? 'Sensor DNS Router Kedap ($currentDns)'
          : (isAdGuardDns
              ? 'Secondary DNS Masih Bocor ($currentDns / $secDns)'
              : 'DNS Router Belum Diarahkan ke AdGuard ($currentDns)'),
      subtitle: isSealed
          ? 'Primary & Secondary DNS terkunci ke ${AppConstants.companionLanHost}. Matikan & nyalakan ulang Wi-Fi HP jika baru diaktifkan.'
          : (isAdGuardDns
              ? 'Kunci Secondary DNS ke ${AppConstants.companionLanHost} agar Android/Windows tidak membypass blokir.'
              : 'Arahkan Primary & Secondary DNS router ke ${AppConstants.companionLanHost} agar pantauan & blokir URL bekerja penuh.${state.routerDnsLockedByIsp ? " (Catatan: akun userAdmin dibatasi ISP — jika gagal, atur via superadmin/AdGuard DHCP.)" : ""}'),
      trailing: isSealed
          ? TextButton(
              onPressed: () async {
                bool allowReboot = false;
                if (state.routerDnsRequiresReboot) {
                  final confirmed = await ConfirmDialog.show(
                    this.context,
                    title: 'Router Perlu Restart',
                    message:
                        'Firmware ${AppConstants.routerModelName} memerlukan restart router (±1–2 menit) agar perubahan DNS DHCP aktif. Lanjutkan?',
                    confirmLabel: 'Lanjutkan & Restart',
                    isDestructive: false,
                  );
                  if (!confirmed || !mounted) return;
                  allowReboot = true;
                }
                final ok = await notifier.configureRouterAdGuardDns(
                  enable: false,
                  allowReboot: allowReboot,
                );
                if (mounted) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(
                      content: Text(
                        ok
                            ? 'DNS router dikembalikan ke default (${AppConstants.defaultRouterIp}).'
                            : (ref.read(parentalStateProvider).errorMessage ??
                                'Gagal mengembalikan DNS router.'),
                      ),
                    ),
                  );
                }
              },
              child: const Text('Default'),
            )
          : ElevatedButton(
              onPressed: () async {
                bool allowReboot = false;
                if (state.routerDnsRequiresReboot) {
                  final confirmed = await ConfirmDialog.show(
                    this.context,
                    title: 'Router Perlu Restart',
                    message:
                        'Firmware ${AppConstants.routerModelName} memerlukan restart router (±1–2 menit) agar perubahan DNS DHCP aktif. Lanjutkan?',
                    confirmLabel: 'Lanjutkan & Restart',
                    isDestructive: false,
                  );
                  if (!confirmed || !mounted) return;
                  allowReboot = true;
                }
                final messenger = ScaffoldMessenger.of(this.context);
                messenger
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    const SnackBar(
                      content: Text('Mengatur DNS router ke AdGuard Home...'),
                    ),
                  );
                final ok = await notifier.configureRouterAdGuardDns(
                  enable: true,
                  allowReboot: allowReboot,
                );
                if (mounted) {
                  messenger
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(
                          ok
                              ? 'DNS router dikunci ke ${AppConstants.companionLanHost}. Matikan & nyalakan ulang Wi-Fi HP.'
                              : (ref.read(parentalStateProvider).errorMessage ??
                                  'Gagal mengatur DNS router.'),
                        ),
                      ),
                    );
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: c.warning,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: Text(isAdGuardDns ? 'Kunci DNS' : 'Aktifkan'),
            ),
    );
  }

  String? _formatIsoTime(String? iso) {
    if (iso == null || iso.isEmpty) return null;
    final parsed = DateTime.tryParse(iso)?.toLocal();
    if (parsed == null) return null;
    final hh = parsed.hour.toString().padLeft(2, '0');
    final mm = parsed.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  List<Widget> _buildAllBlockedRulesCards(
    BuildContext context,
    ParentalDashboardState state,
    ParentalStateNotifier notifier,
  ) {
    final c = context.appColors;
    final cards = <Widget>[];
    final seenInRouter = <String>{};

    for (final g in state.groups) {
      for (final item in g.blockedUrls) {
        final addr = item['address']?.toString() ?? '';
        final oid = item['oid'] as int?;
        if (addr.isEmpty) continue;
        seenInRouter.add(ParentalDashboardState.normalizeDomain(addr));
        cards.add(
          StatusCard(
            leading: AppIcon(AppIcons.shieldWarning, color: c.danger, size: 20),
            title: addr,
            subtitle: 'Router (${g.displayName}) + AdGuard DNS',
            trailing: oid == null
                ? StatusBadge(label: g.displayName, color: c.danger)
                : IconButton(
                    icon: AppIcon(AppIcons.delete, size: 19, color: c.textSecondary),
                    tooltip: 'Hapus dari blokir ${g.displayName}',
                    onPressed: () async {
                      final ok = await notifier.deleteBlockedUrl(
                        groupOid: g.oid,
                        urlOid: oid,
                      );
                      if (mounted) {
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          SnackBar(
                            content: Text(
                              ok
                                  ? '"$addr" dihapus dari blokir ${g.displayName}.'
                                  : (ref.read(parentalStateProvider).errorMessage ??
                                      'Gagal menghapus blokir situs.'),
                            ),
                          ),
                        );
                      }
                    },
                  ),
          ),
        );
      }
    }

    for (final aghDom in state.adGuardBlockedDomains) {
      if (seenInRouter.contains(aghDom)) continue;
      cards.add(
        StatusCard(
          leading: AppIcon(AppIcons.shieldWarning, color: c.danger, size: 20),
          title: aghDom,
          subtitle: 'AdGuard DNS (${AppConstants.companionLanHost})',
          trailing: IconButton(
            icon: AppIcon(AppIcons.delete, size: 19, color: c.textSecondary),
            tooltip: 'Hapus blokir AdGuard DNS',
            onPressed: () async {
              final ok = await notifier.removeAdGuardDomainBlock(aghDom);
              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text(
                      ok
                          ? '"$aghDom" dihapus dari blokir AdGuard DNS.'
                          : 'Gagal menghapus blokir AdGuard DNS.',
                    ),
                  ),
                );
              }
            },
          ),
        ),
      );
    }
    return cards;
  }

  Widget _buildScopeChip(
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

  void _showBlockDomainSheet(
    BuildContext context, {
    required String initialDomain,
  }) {
    final c = context.appColors;
    final ctrl = TextEditingController(
      text: ParentalDashboardState.normalizeDomain(initialDomain),
    );
    final suggestedRoot = _suggestRootDomain(initialDomain);
    final parentalState = ref.read(parentalStateProvider);
    final notifier = ref.read(parentalStateProvider.notifier);

    final targetGroups = parentalState.groups
        .where((g) => g.name.toLowerCase() != 'paused')
        .toList();

    // Cari grup asal perangkat yang sedang dipilih (untuk penanda rekomendasi)
    final preferredGroupOid = _selectedDevice?.groupId;

    AppBottomSheet.show(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final currentDomain =
              ParentalDashboardState.normalizeDomain(ctrl.text);

          return Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              16,
              24,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppBottomSheet.dragHandle(ctx),
                  const SizedBox(height: 16),
                  Text(
                    'Blokir Laman / Domain Web',
                    style: AppTheme.headingMediumOf(ctx),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Masukkan domain ke daftar blokir router ${AppConstants.routerModelName} (per grup atau global semua grup).',
                    style: AppTheme.bodySmallOf(ctx),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: ctrl,
                    autofocus: initialDomain.isEmpty,
                    onChanged: (_) => setSheetState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Domain / Link',
                      hintText: 'contoh: tiktok.com',
                    ),
                  ),
                  if (suggestedRoot != null && currentDomain != suggestedRoot)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: ActionChip(
                        avatar: AppIcon(AppIcons.link, size: 15, color: c.primary),
                        label: Text('Gunakan domain utama: $suggestedRoot'),
                        onPressed: () {
                          ctrl.text = suggestedRoot;
                          setSheetState(() {});
                        },
                      ),
                    ),
                  const SizedBox(height: 16),

                  // Tombol Blokir Global (Semua Profil Grup)
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: currentDomain.isEmpty || targetGroups.isEmpty
                          ? null
                          : () async {
                              Navigator.pop(ctx);
                              final ok = await notifier
                                  .addBlockedUrlGlobal(currentDomain);
                              if (mounted) {
                                ScaffoldMessenger.of(this.context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      ok
                                          ? '"$currentDomain" diblokir secara Global di semua grup.'
                                          : (ref
                                                  .read(parentalStateProvider)
                                                  .errorMessage ??
                                              'Gagal memblokir domain secara global.'),
                                    ),
                                  ),
                                );
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: c.danger,
                        foregroundColor: Colors.white,
                      ),
                      icon: AppIcon(
                        AppIcons.shieldWarning,
                        size: 18,
                        color: Colors.white,
                      ),
                      label: const Text('Blokir Global (Semua Profil Grup)'),
                    ),
                  ),

                  const SizedBox(height: 16),
                  Text(
                    'Atau pilih Profil Grup tertentu:',
                    style: AppTheme.bodyMediumOf(ctx).copyWith(
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (targetGroups.isEmpty)
                    Text(
                      'Profil grup router belum termuat. Silakan refresh data Kontrol.',
                      style: AppTheme.bodySmallOf(ctx),
                    )
                  else
                    ...targetGroups.map((g) {
                      final isPreferred = preferredGroupOid == g.oid;
                      final existingEntry = g.blockedUrls.where((item) {
                        final addr = ParentalDashboardState.normalizeDomain(
                          item['address']?.toString() ?? '',
                        );
                        return addr == currentDomain && currentDomain.isNotEmpty;
                      }).firstOrNull;
                      final alreadyBlocked = existingEntry != null;
                      final urlOid = existingEntry?['oid'] as int?;

                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceVariant,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isPreferred
                                ? c.primary.withValues(alpha: 0.45)
                                : c.border,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isPreferred
                                        ? '${g.displayName} (Grup Perangkat Ini)'
                                        : g.displayName,
                                    style: AppTheme.bodyMediumOf(ctx).copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: c.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    '${g.blockedUrls.length} situs diblokir',
                                    style: AppTheme.bodySmallOf(ctx),
                                  ),
                                ],
                              ),
                            ),
                            if (alreadyBlocked && urlOid != null)
                              TextButton(
                                onPressed: () async {
                                  Navigator.pop(ctx);
                                  final ok = await notifier.deleteBlockedUrl(
                                    groupOid: g.oid,
                                    urlOid: urlOid,
                                  );
                                  if (mounted) {
                                    ScaffoldMessenger.of(this.context)
                                        .showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          ok
                                              ? 'Blokir "$currentDomain" di grup ${g.displayName} dihapus.'
                                              : 'Gagal menghapus blokir.',
                                        ),
                                      ),
                                    );
                                  }
                                },
                                child: Text(
                                  'Hapus Blokir',
                                  style: TextStyle(color: c.danger),
                                ),
                              )
                            else
                              ElevatedButton(
                                onPressed: currentDomain.isEmpty
                                    ? null
                                    : () async {
                                        Navigator.pop(ctx);
                                        final ok = await notifier.addBlockedUrl(
                                          groupOid: g.oid,
                                          url: currentDomain,
                                        );
                                        if (mounted) {
                                          ScaffoldMessenger.of(this.context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                ok
                                                    ? '"$currentDomain" diblokir di grup ${g.displayName}.'
                                                    : (ref
                                                            .read(
                                                                parentalStateProvider)
                                                            .errorMessage ??
                                                        'Gagal menambahkan blokir.'),
                                              ),
                                            ),
                                          );
                                        }
                                      },
                                style: ElevatedButton.styleFrom(
                                  minimumSize: const Size(0, 36),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                ),
                                child: const Text('Blokir Grup'),
                              ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(ctrl.dispose);
  }

  int _asInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v?.toString() ?? '') ?? 0;
  }
}
