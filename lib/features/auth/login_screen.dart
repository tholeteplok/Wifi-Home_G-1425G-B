import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_provider.dart';
import '../../data/nokia/nokia_client.dart';
import '../../data/router_provider.dart';
import '../../data/storage/secure_storage.dart';
import '../../widgets/app_icon.dart';
import '../dashboard/home_scaffold.dart';

/// Screen login pertama kali + setup router.
/// Mendukung Mode Siang/Malam dan ikon Solar Line-Duotone.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameCtrl = TextEditingController(text: 'userAdmin');
  final _passwordCtrl = TextEditingController();
  final _secureStorage = SecureStorageService();

  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _checkExistingCredentials();
  }

  Future<void> _checkExistingCredentials() async {
    final creds = await _secureStorage.loadCredentials();
    if (creds != null && mounted) {
      // Langsung masuk ke Beranda agar data cache tampil instan (< 0.2 detik);
      // autentikasi sesi router ditangani otomatis saat sinkronisasi di latar belakang.
      _navigateToDashboard();
    }
  }

  Future<void> _doLogin() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      // Gunakan singleton nokiaClientProvider (tanpa dispose) agar sesi login
      // langsung diwariskan ke HomeScaffold tanpa perlu login ulang.
      final client = ref.read(nokiaClientProvider);
      client.invalidateSession();
      final success = await client.login(
        _usernameCtrl.text.trim(),
        _passwordCtrl.text,
      );

      if (success) {
        await _secureStorage.saveCredentials(
          username: _usernameCtrl.text.trim(),
          password: _passwordCtrl.text,
          routerIp: AppConstants.defaultRouterIp,
        );
        if (mounted) _navigateToDashboard();
      } else {
        if (!mounted) return;
        setState(() {
          _errorMessage = 'Username atau password salah.';
        });
      }
    } on NokiaLoginException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.statusCode == 403 || e.statusCode == 401) {
          _errorMessage = 'Username atau password salah.';
        } else {
          _errorMessage = 'Gagal login: ${e.message}';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Router tidak terjangkau (${AppConstants.defaultRouterIp}).\nPastikan HP terhubung ke Wi-Fi rumah.';
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _navigateToDashboard() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const HomeScaffold()),
    );
  }

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final isDark = context.isDarkMode;

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Tombol ganti tema siang/malam
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: isDark ? 'Mode Siang' : 'Mode Malam',
                  onPressed: () {
                    final brightness = MediaQuery.platformBrightnessOf(context);
                    ref
                        .read(themeModeProvider.notifier)
                        .toggleLightDark(brightness);
                  },
                  icon: AppIcon(
                    isDark ? AppIcons.sun : AppIcons.moon,
                    color: isDark ? c.warning : c.textSecondary,
                    size: 22,
                  ),
                ),
              ),
              const SizedBox(height: 24),

              // Logo & Judul
              Center(
                child: Column(
                  children: [
                    Container(
                      width: 86,
                      height: 86,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: c.primary.withValues(alpha: 0.28),
                            blurRadius: 18,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: Image.asset(
                          'assets/icons/home_icon.webp',
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text('Home Wi-Fi', style: AppTheme.headingLargeOf(context)),
                    const SizedBox(height: 8),
                    Text(
                      'Kendali penuh router Nokia G-1425G-B Anda',
                      style: AppTheme.bodyMediumOf(context),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 44),

              // Form Login
              Form(
                key: _formKey,
                child: Column(
                  children: [
                    TextFormField(
                      controller: _usernameCtrl,
                      decoration: InputDecoration(
                        labelText: 'Username',
                        hintText: 'userAdmin',
                        prefixIcon: Padding(
                          padding: const EdgeInsets.all(12),
                          child: AppIcon(
                            AppIcons.user,
                            size: 20,
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                      textInputAction: TextInputAction.next,
                      validator: (v) =>
                          (v == null || v.isEmpty) ? 'Username diperlukan' : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _passwordCtrl,
                      obscureText: _obscurePassword,
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: Padding(
                          padding: const EdgeInsets.all(12),
                          child: AppIcon(
                            AppIcons.lock,
                            size: 20,
                            color: c.textSecondary,
                          ),
                        ),
                        suffixIcon: IconButton(
                          icon: AppIcon(
                            _obscurePassword ? AppIcons.eyeClosed : AppIcons.eye,
                            size: 20,
                            color: c.textSecondary,
                          ),
                          onPressed: () => setState(
                            () => _obscurePassword = !_obscurePassword,
                          ),
                        ),
                      ),
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _doLogin(),
                      validator: (v) =>
                          (v == null || v.isEmpty) ? 'Password diperlukan' : null,
                    ),
                    const SizedBox(height: 8),

                    if (_errorMessage != null)
                      Container(
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: c.danger.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                          border:
                              Border.all(color: c.danger.withValues(alpha: 0.35)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AppIcon(
                              AppIcons.error,
                              color: c.danger,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _errorMessage!,
                                style: TextStyle(
                                  color: c.danger,
                                  fontSize: 13,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                    const SizedBox(height: 24),

                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : _doLogin,
                        child: _isLoading
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Masuk'),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 40),

              Center(
                child: Text(
                  'Menghubungi router di ${AppConstants.defaultRouterIp}',
                  style: AppTheme.bodySmallOf(context),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
