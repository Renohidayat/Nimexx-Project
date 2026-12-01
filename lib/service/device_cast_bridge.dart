import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Platform channel bridge for Android LAN discovery helpers, system wireless
/// display shortcuts, and native Picture-in-Picture (PiP).
class DeviceCastBridge {
  DeviceCastBridge._();
  static final DeviceCastBridge instance = DeviceCastBridge._();

  static const MethodChannel _channel =
      MethodChannel('com.rennv.nimexxv2/device_cast');

  final ValueNotifier<bool> isInPipModeNotifier = ValueNotifier<bool>(false);
  bool _initialized = false;

  void init() {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onPipChanged') {
        final inPip = call.arguments == true;
        if (isInPipModeNotifier.value != inPip) {
          isInPipModeNotifier.value = inPip;
        }
      }
    });
  }

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<String?> getLocalIpAddress() async {
    if (!_isAndroid) return null;
    try {
      final ip = await _channel.invokeMethod<String>('getLocalIpAddress');
      if (ip != null && ip.trim().isNotEmpty) {
        return ip.trim();
      }
    } catch (_) {}
    return null;
  }

  Future<bool> acquireMulticastLock() async {
    if (!_isAndroid) return true;
    try {
      return await _channel.invokeMethod<bool>('acquireMulticastLock') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> releaseMulticastLock() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('releaseMulticastLock');
    } catch (_) {}
  }

  Future<bool> openSystemCastSettings() async {
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openCastSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isPipSupported() async {
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('isPipSupported') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> setAutoPip({
    required bool enabled,
    int aspectWidth = 16,
    int aspectHeight = 9,
  }) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setAutoPip', {
        'enabled': enabled,
        'aspectWidth': aspectWidth,
        'aspectHeight': aspectHeight,
      });
    } catch (_) {}
  }

  Future<bool> enterPipMode({
    int aspectWidth = 16,
    int aspectHeight = 9,
  }) async {
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('enterPipMode', {
            'aspectWidth': aspectWidth,
            'aspectHeight': aspectHeight,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }
}
