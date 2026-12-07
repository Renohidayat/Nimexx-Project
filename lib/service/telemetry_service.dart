import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

/// Ring-buffered error & playback QoE telemetry service.
/// Persists recent events locally in Hive and best-effort ships sampled telemetry to Firestore.
class TelemetryService {
  TelemetryService._();

  static const String _boxName = 'api_cache';
  static const String _localKey = 'telemetry_ring_buffer_v1';
  static const int _maxLocalEntries = 40;

  static Future<void> recordError(
    Object error,
    StackTrace? stack, {
    String context = 'unhandled',
    bool fatal = false,
  }) async {
    final entry = <String, dynamic>{
      'type': 'error',
      'context': context,
      'fatal': fatal,
      'message': error.toString().substring(
            0,
            error.toString().length > 400 ? 400 : error.toString().length,
          ),
      'stack': stack == null
          ? ''
          : stack.toString().substring(
                0,
                stack.toString().length > 800 ? 800 : stack.toString().length,
              ),
      'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
      'ts': DateTime.now().toIso8601String(),
    };

    debugPrint('📉 [Telemetry:$context] ${entry['message']}');
    _appendLocal(entry);
    unawaited(_shipToFirestore(entry));
  }

  static Future<void> recordPlayerQoE({
    required String event,
    required String episodeId,
    String quality = '',
    String driver = '',
    int? startupLatencyMs,
    bool viaProxy = false,
    String? detail,
  }) async {
    final entry = <String, dynamic>{
      'type': 'qoe',
      'event': event,
      'episodeId': episodeId,
      'quality': quality,
      'driver': driver,
      'viaProxy': viaProxy,
      if (startupLatencyMs != null) 'startupLatencyMs': startupLatencyMs,
      if (detail != null && detail.isNotEmpty) 'detail': detail,
      'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
      'ts': DateTime.now().toIso8601String(),
    };

    _appendLocal(entry);
    unawaited(_shipToFirestore(entry));
  }

  static void _appendLocal(Map<String, dynamic> entry) {
    try {
      if (!Hive.isBoxOpen(_boxName)) return;
      final box = Hive.box(_boxName);
      final raw = box.get(_localKey);
      final List<dynamic> current =
          raw is List ? List<dynamic>.from(raw) : <dynamic>[];
      current.add(entry);
      if (current.length > _maxLocalEntries) {
        current.removeRange(0, current.length - _maxLocalEntries);
      }
      box.put(_localKey, current);
    } catch (_) {}
  }

  static Future<void> _shipToFirestore(Map<String, dynamic> entry) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      await FirebaseFirestore.instance.collection('telemetry_events').add({
        ...entry,
        'uid': user.uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }
}
