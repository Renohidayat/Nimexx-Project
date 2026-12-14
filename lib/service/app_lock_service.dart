import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import '../theme/nimexx_theme.dart';
import 'device_platform_service.dart';

/// Optional PIN + Android Biometric app lock gate backed by local Hive config.
class AppLockService extends ChangeNotifier {
  AppLockService._();
  static final AppLockService instance = AppLockService._();

  static const String _enabledKey = 'app_lock_enabled_v1';
  static const String _pinKey = 'app_lock_pin_v1';
  static const String _biometricKey = 'app_lock_biometric_v1';

  bool _unlockedThisSession = false;
  DateTime? _suppressLockUntil;

  void suppressAutoLockFor(Duration duration) {
    _suppressLockUntil = DateTime.now().add(duration);
  }

  void clearLockSuppression() {
    _suppressLockUntil = null;
  }

  Box? get _box => Hive.isBoxOpen('api_cache') ? Hive.box('api_cache') : null;

  bool get isLockEnabled => _box?.get(_enabledKey, defaultValue: false) == true;
  bool get isBiometricPreferred =>
      _box?.get(_biometricKey, defaultValue: true) == true;
  bool get hasPinSet => ((_box?.get(_pinKey) ?? '').toString()).length >= 4;
  bool get isLocked => isLockEnabled && hasPinSet && !_unlockedThisSession;

  String _obfuscatePin(String pin) =>
      base64Encode(utf8.encode('nimexx_pin::$pin'));

  Future<void> enableWithPin(String pin, {bool useBiometric = true}) async {
    final clean = pin.trim();
    if (clean.length < 4) return;
    await _box?.put(_pinKey, _obfuscatePin(clean));
    await _box?.put(_biometricKey, useBiometric);
    await _box?.put(_enabledKey, true);
    _unlockedThisSession = true;
    notifyListeners();
  }

  Future<void> disableLock() async {
    await _box?.put(_enabledKey, false);
    _unlockedThisSession = true;
    notifyListeners();
  }

  bool verifyPin(String input) {
    final stored = (_box?.get(_pinKey) ?? '').toString();
    if (stored.isEmpty) return false;
    final ok = stored == _obfuscatePin(input.trim());
    if (ok) {
      _unlockedThisSession = true;
      notifyListeners();
    }
    return ok;
  }

  Future<bool> unlockWithBiometric() async {
    final canBio = await DevicePlatformService.instance.canUseBiometrics();
    if (!canBio) return false;
    final ok = await DevicePlatformService.instance.authenticateBiometric(
      title: 'Kunci Aplikasi Nimexx',
      subtitle: !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
          ? 'Gunakan Face ID, Touch ID, atau kode sandi untuk membuka aplikasi'
          : 'Gunakan sidik jari atau kunci layar untuk membuka aplikasi',
    );
    if (ok) {
      _unlockedThisSession = true;
      notifyListeners();
    }
    return ok;
  }

  void lockSession() {
    final until = _suppressLockUntil;
    if (until != null && DateTime.now().isBefore(until)) {
      return;
    }
    _suppressLockUntil = null;
    _unlockedThisSession = false;
    notifyListeners();
  }
}

/// Overlay lock screen displayed above the Navigator tree when App Lock is enabled.
class AppLockGate extends StatefulWidget {
  final Widget child;
  const AppLockGate({super.key, required this.child});

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> {
  final TextEditingController _pinCtrl = TextEditingController();
  String? _errorText;
  bool _promptedBiometric = false;

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _tryBiometric() async {
    final ok = await AppLockService.instance.unlockWithBiometric();
    if (!ok && mounted) {
      setState(() => _errorText = 'Silakan masukkan PIN untuk membuka aplikasi.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppLockService.instance,
      builder: (context, _) {
        final locked = AppLockService.instance.isLocked;
        if (!locked) {
          _promptedBiometric = false;
        } else if (!_promptedBiometric &&
            AppLockService.instance.isBiometricPreferred) {
          _promptedBiometric = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _tryBiometric();
          });
        }
        return Stack(
          children: [
            widget.child,
            if (locked)
              Positioned.fill(
                child: Scaffold(
                  backgroundColor: NimexxColors.canvas,
                  body: SafeArea(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 340),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.lock_rounded,
                                  size: 46, color: NimexxColors.accentBright),
                              const SizedBox(height: 12),
                              Text('Nimexx Terkunci',
                                  style: NimexxTypography.headline()),
                              const SizedBox(height: 6),
                              Text(
                                'Masukkan PIN atau gunakan Biometrik untuk melanjutkan',
                                textAlign: TextAlign.center,
                                style: NimexxTypography.caption(),
                              ),
                              const SizedBox(height: 18),
                              TextField(
                                controller: _pinCtrl,
                                keyboardType: TextInputType.number,
                                obscureText: true,
                                maxLength: 6,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    letterSpacing: 6),
                                decoration: InputDecoration(
                                  counterText: '',
                                  hintText: '••••',
                                  errorText: _errorText,
                                  filled: true,
                                  fillColor: NimexxColors.surfaceElevated,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: ElevatedButton(
                                      onPressed: () {
                                        if (!AppLockService.instance
                                            .verifyPin(_pinCtrl.text)) {
                                          setState(
                                              () => _errorText = 'PIN salah');
                                        }
                                      },
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor:
                                            NimexxColors.accentBright,
                                        foregroundColor: Colors.white,
                                      ),
                                      child: const Text('Buka Kunci'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton(
                                    tooltip: 'Biometrik',
                                    icon: const Icon(Icons.fingerprint_rounded,
                                        size: 28,
                                        color: NimexxColors.accentBright),
                                    onPressed: _tryBiometric,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
