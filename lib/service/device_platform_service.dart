import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Unified native Android bridge for brightness, volume, media notification
/// controls, biometric prompt, app file directory, and home widget updates.
class DevicePlatformService {
  DevicePlatformService._() {
    _channel.setMethodCallHandler(_handleNativeMethod);
  }

  static final DevicePlatformService instance = DevicePlatformService._();
  static const MethodChannel _channel = MethodChannel('com.rennv.nimexxv2/platform_utils');

  VoidCallback? onMediaPlayPauseAction;
  VoidCallback? onMediaNextAction;
  void Function(Duration position)? onMediaSeekAction;
  Future<void> Function()? onBackgroundRefreshRequested;
  void Function(Map<String, dynamic> extras)? onNotificationExtrasReceived;
  void Function(String deepLink)? onDeepLinkReceived;

  Future<void> _handleNativeMethod(MethodCall call) async {
    if (call.method == 'onMediaAction') {
      final action = call.arguments?.toString() ?? '';
      if (action == 'play_pause') {
        onMediaPlayPauseAction?.call();
      } else if (action == 'next') {
        onMediaNextAction?.call();
      } else if (action.startsWith('seek:')) {
        final ms = int.tryParse(action.substring(5));
        if (ms != null && ms >= 0) {
          onMediaSeekAction?.call(Duration(milliseconds: ms));
        }
      }
    } else if (call.method == 'onNotificationExtras') {
      final raw = call.arguments;
      if (raw is Map) {
        final normalized = <String, dynamic>{};
        raw.forEach((k, v) {
          if (k != null && v != null) normalized[k.toString()] = v;
        });
        onNotificationExtrasReceived?.call(normalized);
      }
    } else if (call.method == 'onDeepLinkUri') {
      final uri = call.arguments?.toString() ?? '';
      if (uri.isNotEmpty) {
        onDeepLinkReceived?.call(uri);
      }
    } else if (call.method == 'onBackgroundRefresh') {
      final handler = onBackgroundRefreshRequested;
      if (handler != null) {
        await handler();
      }
    }
  }

  Future<Map<String, dynamic>> consumePendingLaunchPayload() async {
    if (kIsWeb) return const {};
    try {
      final res = await _channel.invokeMethod<dynamic>(
        'consumePendingLaunchPayload',
      );
      if (res is Map) {
        final out = <String, dynamic>{};
        res.forEach((k, v) {
          if (k != null && v != null) out[k.toString()] = v;
        });
        return out;
      }
      return const {};
    } catch (_) {
      return const {};
    }
  }

  Future<String?> getAppStorageDir() async {
    if (kIsWeb) return null;
    try {
      return await _channel.invokeMethod<String>('getAppStorageDir');
    } catch (_) {
      return null;
    }
  }

  Future<double> getScreenBrightness() async {
    if (kIsWeb) return 0.5;
    try {
      final val = await _channel.invokeMethod<double>('getScreenBrightness');
      return (val ?? 0.5).clamp(0.03, 1.0);
    } catch (_) {
      return 0.5;
    }
  }

  Future<void> setScreenBrightness(double value) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<bool>('setScreenBrightness', {'value': value});
    } catch (_) {}
  }

  Future<void> resetScreenBrightness() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<bool>('setScreenBrightness', {'value': -1.0});
    } catch (_) {}
  }

  Future<double> getMediaVolume() async {
    if (kIsWeb) return 0.5;
    try {
      final val = await _channel.invokeMethod<double>('getMediaVolume');
      return (val ?? 0.5).clamp(0.0, 1.0);
    } catch (_) {
      return 0.5;
    }
  }

  Future<void> setMediaVolume(double value) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<bool>('setMediaVolume', {
        'value': value.clamp(0.0, 1.0),
      });
    } catch (_) {}
  }

  Future<bool> hasAudioPermission() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('hasAudioPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestAudioPermission() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('requestAudioPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> setVoiceAudioRoute({required bool speaker}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return false;
    try {
      return await _channel.invokeMethod<bool>('setVoiceAudioRoute', {
            'speaker': speaker,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> restorePlaybackAudioRoute() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return false;
    try {
      return await _channel.invokeMethod<bool>('restorePlaybackAudioRoute') ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> updateMediaNotification({
    required String title,
    required String subtitle,
    required bool isPlaying,
    bool hasNext = false,
    int? positionMs,
    int? durationMs,
  }) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<bool>('updateMediaNotification', {
        'title': title,
        'subtitle': subtitle,
        'isPlaying': isPlaying,
        'hasNext': hasNext,
        if (positionMs != null) 'positionMs': positionMs,
        if (durationMs != null) 'durationMs': durationMs,
      });
    } catch (_) {}
  }

  Future<void> clearMediaNotification() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<bool>('clearMediaNotification');
    } catch (_) {}
  }

  Future<bool> canUseBiometrics() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('canUseBiometrics') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticateBiometric({
    String title = 'Buka Kunci Nimexx',
    String subtitle = 'Gunakan sidik jari atau kunci perangkat',
  }) async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('authenticateBiometric', {
            'title': title,
            'subtitle': subtitle,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> updateScheduleWidget({
    required String title,
    required String body,
  }) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<bool>('updateScheduleWidget', {
        'title': title,
        'body': body,
      });
    } catch (_) {}
  }
}
