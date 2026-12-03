import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';

enum AppGateMode {
  none,
  maintenance,
  forceUpdate,
}

class AnnouncementState {
  final bool enabled;
  final String title;
  final String message;

  const AnnouncementState({
    required this.enabled,
    required this.title,
    required this.message,
  });

  factory AnnouncementState.none() =>
      const AnnouncementState(enabled: false, title: '', message: '');

  bool get isVisible =>
      enabled && (title.trim().isNotEmpty || message.trim().isNotEmpty);
}

class AppGateState {
  final AppGateMode mode;
  final String currentVersion;
  final int currentBuildNumber;
  final String minVersion;
  final int minBuildNumber;
  final String latestVersion;
  final String title;
  final String reason;
  final String downloadUrl;
  final String? startDate;
  final String? endDate;
  final int? durationMinutes;
  final List<String> newFeatures;
  final bool isChecking;

  const AppGateState({
    required this.mode,
    required this.currentVersion,
    required this.currentBuildNumber,
    required this.minVersion,
    required this.minBuildNumber,
    required this.latestVersion,
    required this.title,
    required this.reason,
    required this.downloadUrl,
    this.startDate,
    this.endDate,
    this.durationMinutes,
    this.newFeatures = const [],
    this.isChecking = false,
  });

  factory AppGateState.none({
    String currentVersion = RemoteConfigService.fallbackAppVersion,
    int currentBuildNumber = RemoteConfigService.fallbackBuildNumber,
  }) {
    return AppGateState(
      mode: AppGateMode.none,
      currentVersion: currentVersion,
      currentBuildNumber: currentBuildNumber,
      minVersion: currentVersion,
      minBuildNumber: currentBuildNumber,
      latestVersion: currentVersion,
      title: '',
      reason: '',
      downloadUrl: RemoteConfigService.defaultUpdateLink,
    );
  }

  bool get isBlocked => mode != AppGateMode.none;
  bool get isMaintenance => mode == AppGateMode.maintenance;
  bool get isForceUpdate => mode == AppGateMode.forceUpdate;

  String get targetVersionLabel {
    if (latestVersion.trim().isNotEmpty &&
        RemoteConfigService.compareVersions(latestVersion, minVersion) >= 0) {
      return latestVersion.trim();
    }
    return minVersion.trim().isNotEmpty ? minVersion.trim() : currentVersion;
  }

  AppGateState copyWith({
    AppGateMode? mode,
    String? currentVersion,
    int? currentBuildNumber,
    String? minVersion,
    int? minBuildNumber,
    String? latestVersion,
    String? title,
    String? reason,
    String? downloadUrl,
    String? startDate,
    String? endDate,
    int? durationMinutes,
    List<String>? newFeatures,
    bool? isChecking,
  }) {
    return AppGateState(
      mode: mode ?? this.mode,
      currentVersion: currentVersion ?? this.currentVersion,
      currentBuildNumber: currentBuildNumber ?? this.currentBuildNumber,
      minVersion: minVersion ?? this.minVersion,
      minBuildNumber: minBuildNumber ?? this.minBuildNumber,
      latestVersion: latestVersion ?? this.latestVersion,
      title: title ?? this.title,
      reason: reason ?? this.reason,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      newFeatures: newFeatures ?? this.newFeatures,
      isChecking: isChecking ?? this.isChecking,
    );
  }
}

class RemoteConfigService {
  static const String _defaultApiUrl = 'https://ylnime-api.vercel.app/api/v1';
  static const String defaultUpdateLink =
      'https://play.google.com/store/apps/details?id=com.rennv.nimexxv2';
  static const String defaultShareAwardUrl = 'https://nimexxx-77c82.web.app/award';
  static const String fallbackAppVersion = '1.0.0';
  static const int fallbackBuildNumber = 1;
  static const String _liveCacheKey = 'app_config_live_overrides_v1';
  static const String _adminUidCacheKey = 'app_config_admin_uid_v1';

  static const MethodChannel _appInfoChannel =
      MethodChannel('com.rennv.nimexxv2/app_info');

  static String _baseUrl = _defaultApiUrl;
  static String _installedVersion = fallbackAppVersion;
  static int _installedBuildNumber = fallbackBuildNumber;
  static bool _isInitialized = false;
  static bool _isAdminSession = false;

  static Map<String, dynamic> _liveOverrides = <String, dynamic>{};
  static StreamSubscription<RemoteConfigUpdate>? _configUpdateSub;
  static StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
      _liveConfigSub;
  static StreamSubscription<User?>? _authWatchSub;
  static Future<void>? _launchSyncFuture;

  static final ValueNotifier<AppGateState> gateNotifier =
      ValueNotifier<AppGateState>(AppGateState.none());

  static final ValueNotifier<AnnouncementState> announcementNotifier =
      ValueNotifier<AnnouncementState>(AnnouncementState.none());

  static String get baseUrl => _baseUrl;
  static String get installedVersion => _installedVersion;
  static int get installedBuildNumber => _installedBuildNumber;
  static bool get isAdminSession => _isAdminSession;
  static bool get hasLiveOverrides => _liveOverrides.isNotEmpty;

  static void setAdminSession(bool isAdmin) {
    try {
      if (Hive.isBoxOpen('api_cache')) {
        final box = Hive.box('api_cache');
        if (isAdmin) {
          final uid = FirebaseAuth.instance.currentUser?.uid;
          if (uid != null && uid.isNotEmpty) {
            box.put(_adminUidCacheKey, uid);
          }
        } else {
          box.delete(_adminUidCacheKey);
        }
      }
    } catch (_) {}
    if (_isAdminSession == isAdmin) return;
    _isAdminSession = isAdmin;
    _syncStateFromConfig();
  }

  static void _restoreCachedAdminSession() {
    try {
      if (!Hive.isBoxOpen('api_cache')) return;
      final cachedUid = Hive.box('api_cache').get(_adminUidCacheKey)?.toString();
      final currentUid = FirebaseAuth.instance.currentUser?.uid;
      if (cachedUid != null && cachedUid.isNotEmpty && cachedUid == currentUid) {
        _isAdminSession = true;
      }
    } catch (_) {}
  }

  static Future<void> _verifyAdminRoleForUser(User? user) async {
    if (user == null) {
      setAdminSession(false);
      return;
    }
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get()
          .timeout(const Duration(seconds: 4));
      final role = doc.data()?['role']?.toString().trim();
      setAdminSession(role == 'admin');
    } catch (_) {}
  }

  @visibleForTesting
  static void applyLiveOverridesForTesting(Map<String, dynamic> overrides) {
    _liveOverrides = Map<String, dynamic>.from(overrides);
    _syncStateFromConfig();
  }

  @visibleForTesting
  static void resetForTesting() {
    _liveOverrides = <String, dynamic>{};
    _isAdminSession = false;
    _isInitialized = false;
    _baseUrl = _defaultApiUrl;
    gateNotifier.value = AppGateState.none();
    announcementNotifier.value = AnnouncementState.none();
  }

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return _defaultApiUrl;
    return trimmed.endsWith('/api/v1') ? trimmed : '$trimmed/api/v1';
  }

  /// Validates external download/update URLs to allow only safe HTTP/HTTPS/Market links.
  static String sanitizeUpdateUrl(
    String? rawUrl, {
    String fallback = defaultUpdateLink,
  }) {
    final candidate = (rawUrl ?? '').trim();
    if (candidate.isEmpty) return fallback;
    final uri = Uri.tryParse(candidate);
    if (uri == null) return fallback;
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'https' && uri.host.isNotEmpty) {
      return candidate;
    }
    if (scheme == 'market' && uri.queryParameters.containsKey('id')) {
      return candidate;
    }
    return fallback;
  }

  static List<int> _parseVersionParts(String raw) {
    final clean = raw.split('+').first.split('-').first.trim();
    if (clean.isEmpty) return const [0];
    return clean.split('.').map((seg) {
      final digits = RegExp(r'^\d+').stringMatch(seg.trim());
      return int.tryParse(digits ?? '') ?? 0;
    }).toList();
  }

  /// Returns negative if `a < b`, `0` if equal, and positive if `a > b`.
  static int compareVersions(String a, String b) {
    final partsA = _parseVersionParts(a);
    final partsB = _parseVersionParts(b);
    final maxLen =
        partsA.length > partsB.length ? partsA.length : partsB.length;

    for (int i = 0; i < maxLen; i++) {
      final va = i < partsA.length ? partsA[i] : 0;
      final vb = i < partsB.length ? partsB[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  /// Checks whether the installed app fails the minimum version/build gate.
  static bool isVersionOutdated({
    required String currentVersion,
    required int currentBuildNumber,
    required String minVersion,
    required int minBuildNumber,
    String latestVersion = '',
    bool forceUpdateFlag = false,
  }) {
    if (minBuildNumber > 0 && currentBuildNumber < minBuildNumber) {
      return true;
    }
    if (minVersion.trim().isNotEmpty &&
        compareVersions(currentVersion, minVersion) < 0) {
      return true;
    }
    if (forceUpdateFlag &&
        latestVersion.trim().isNotEmpty &&
        compareVersions(currentVersion, latestVersion) < 0) {
      return true;
    }
    return false;
  }

  /// Computes deterministic [AppGateState] from config values + installed app version.
  static AppGateState evaluateGateState({
    required bool maintenance,
    required String currentVersion,
    required int currentBuildNumber,
    required String minVersion,
    required int minBuildNumber,
    required String latestVersion,
    required bool forceUpdateFlag,
    required String updateLink,
    String? maintenanceTitle,
    String? maintenanceReason,
    String? maintenanceStartDate,
    String? maintenanceEndDate,
    int? maintenanceDurationMinutes,
    String? updateTitle,
    String? updateMessage,
    List<String>? newFeatures,
    bool isChecking = false,
  }) {
    final safeUrl = sanitizeUpdateUrl(updateLink);
    final parsedFeatures = newFeatures ?? const <String>[];

    if (maintenance) {
      final resolvedReason = (maintenanceReason ?? '').trim().isNotEmpty
          ? maintenanceReason!.trim()
          : 'Aplikasi sedang dalam tahap pemeliharaan untuk meningkatkan performa dan keamanan layanan.';
      return AppGateState(
        mode: AppGateMode.maintenance,
        currentVersion: currentVersion,
        currentBuildNumber: currentBuildNumber,
        minVersion: minVersion,
        minBuildNumber: minBuildNumber,
        latestVersion: latestVersion,
        title: (maintenanceTitle ?? '').trim().isNotEmpty
            ? maintenanceTitle!.trim()
            : 'Pemeliharaan Sistem',
        reason: resolvedReason,
        downloadUrl: safeUrl,
        startDate: maintenanceStartDate,
        endDate: maintenanceEndDate,
        durationMinutes: maintenanceDurationMinutes,
        newFeatures: parsedFeatures,
        isChecking: isChecking,
      );
    }

    if (isVersionOutdated(
      currentVersion: currentVersion,
      currentBuildNumber: currentBuildNumber,
      minVersion: minVersion,
      minBuildNumber: minBuildNumber,
      latestVersion: latestVersion,
      forceUpdateFlag: forceUpdateFlag,
    )) {
      final resolvedReason = (updateMessage ?? '').trim().isNotEmpty
          ? updateMessage!.trim()
          : 'Demi keamanan akun dan kelancaran streaming, silakan perbarui Nimexx ke versi terbaru untuk melanjutkan.';
      return AppGateState(
        mode: AppGateMode.forceUpdate,
        currentVersion: currentVersion,
        currentBuildNumber: currentBuildNumber,
        minVersion: minVersion,
        minBuildNumber: minBuildNumber,
        latestVersion: latestVersion,
        title: (updateTitle ?? '').trim().isNotEmpty
            ? updateTitle!.trim()
            : 'Pembaruan Wajib Tersedia',
        reason: resolvedReason,
        downloadUrl: safeUrl,
        newFeatures: parsedFeatures,
        isChecking: isChecking,
      );
    }

    return AppGateState.none(
      currentVersion: currentVersion,
      currentBuildNumber: currentBuildNumber,
    ).copyWith(isChecking: isChecking);
  }

  static bool _readBool(String key, bool Function() rcFallback, bool def) {
    if (_liveOverrides.containsKey(key)) {
      final v = _liveOverrides[key];
      if (v is bool) return v;
      if (v is String) return v.toLowerCase() == 'true';
    }
    if (!kIsWeb && _isInitialized) {
      try {
        return rcFallback();
      } catch (_) {}
    }
    return def;
  }

  static int _readInt(String key, int Function() rcFallback, int def) {
    if (_liveOverrides.containsKey(key)) {
      final v = _liveOverrides[key];
      if (v is num) return v.toInt();
      if (v is String) return int.tryParse(v.trim()) ?? def;
    }
    if (!kIsWeb && _isInitialized) {
      try {
        return rcFallback();
      } catch (_) {}
    }
    return def;
  }

  static String _readString(String key, String Function() rcFallback, String def) {
    if (_liveOverrides.containsKey(key)) {
      final v = _liveOverrides[key];
      if (v != null) return v.toString();
    }
    if (!kIsWeb && _isInitialized) {
      try {
        return rcFallback();
      } catch (_) {}
    }
    return def;
  }

  static bool get isMaintenance => _readBool(
        'maintenance',
        () => FirebaseRemoteConfig.instance.getBool('maintenance'),
        false,
      );

  static String get updateLink {
    final value = _readString(
      'update_link',
      () => FirebaseRemoteConfig.instance.getString('update_link'),
      defaultUpdateLink,
    );
    return sanitizeUpdateUrl(value);
  }

  static String get shareAwardUrl {
    final value = _readString(
      'share_award_url',
      () => FirebaseRemoteConfig.instance.getString('share_award_url'),
      defaultShareAwardUrl,
    );
    return sanitizeUpdateUrl(value, fallback: defaultShareAwardUrl);
  }

  /// Determines whether the special Year-End Award Event banner is active.
  ///
  /// Supported `award_event_mode` values: `'auto'` (Dec 1-Jan 10), `'on'`, `'off'`.
  static bool isAwardEventSeason({DateTime? now, String? modeOverride}) {
    String mode = (modeOverride ?? '').trim().toLowerCase();
    if (mode.isEmpty) {
      mode = _readString(
        'award_event_mode',
        () => FirebaseRemoteConfig.instance.getString('award_event_mode'),
        'auto',
      ).trim().toLowerCase();
      if (mode.isEmpty) mode = 'auto';
    }

    if (mode == 'on' || mode == 'true' || mode == '1') return true;
    if (mode == 'off' || mode == 'false' || mode == '0') return false;

    final current = now ?? DateTime.now();
    return current.month == 12 || (current.month == 1 && current.day <= 10);
  }

  /// Resolves target recap year (Jan 1-10 still celebrates previous year).
  static int resolveAwardEventYear({DateTime? now, int? overrideYear}) {
    int configuredYear = overrideYear ??
        _readInt(
          'award_event_year',
          () => FirebaseRemoteConfig.instance.getInt('award_event_year'),
          0,
        );
    if (configuredYear >= 2024) return configuredYear;

    final current = now ?? DateTime.now();
    if (current.month == 1 && current.day <= 10) {
      return current.year - 1;
    }
    return current.year;
  }

  static bool get isAwardEventActive => isAwardEventSeason();
  static int get awardEventYear => resolveAwardEventYear();

  static String? get maintenanceStartDate {
    final value = _readString(
      'maintenance_start_date',
      () => FirebaseRemoteConfig.instance.getString('maintenance_start_date'),
      '',
    ).trim();
    return value.isEmpty ? null : value;
  }

  static String? get maintenanceEndDate {
    final value = _readString(
      'maintenance_end_date',
      () => FirebaseRemoteConfig.instance.getString('maintenance_end_date'),
      '',
    ).trim();
    return value.isEmpty ? null : value;
  }

  static String? get maintenanceReason {
    final value = _readString(
      'maintenance_reason',
      () => FirebaseRemoteConfig.instance.getString('maintenance_reason'),
      '',
    ).trim();
    return value.isEmpty ? null : value;
  }

  static List<String>? get newFeatures {
    if (_liveOverrides.containsKey('new_features')) {
      final raw = _liveOverrides['new_features'];
      if (raw is List) {
        return raw
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
      if (raw is String && raw.trim().isNotEmpty) {
        try {
          final parsed = json.decode(raw);
          if (parsed is List) {
            return parsed.map((e) => e.toString()).toList();
          }
        } catch (_) {
          return raw
              .split('\n')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList();
        }
      }
      return const [];
    }
    if (kIsWeb || !_isInitialized) return null;
    try {
      final value = FirebaseRemoteConfig.instance.getString('new_features');
      if (value.isEmpty) return null;
      final List<dynamic> featuresList = json.decode(value);
      return featuresList.map((e) => e.toString()).toList();
    } catch (e) {
      debugPrint('Error parsing new_features: $e');
      return null;
    }
  }

  static String? get maintenanceTitle {
    final value = _readString(
      'maintenance_title',
      () => FirebaseRemoteConfig.instance.getString('maintenance_title'),
      '',
    ).trim();
    return value.isEmpty ? null : value;
  }

  static int? get maintenanceDurationMinutes {
    final value = _readInt(
      'maintenance_duration_minutes',
      () =>
          FirebaseRemoteConfig.instance.getInt('maintenance_duration_minutes'),
      0,
    );
    return value <= 0 ? null : value;
  }

  static String get minVersion {
    final value = _readString(
      'min_version',
      () => FirebaseRemoteConfig.instance.getString('min_version'),
      fallbackAppVersion,
    ).trim();
    return value.isEmpty ? fallbackAppVersion : value;
  }

  static int get minBuildNumber {
    final value = _readInt(
      'min_build_number',
      () => FirebaseRemoteConfig.instance.getInt('min_build_number'),
      fallbackBuildNumber,
    );
    return value <= 0 ? fallbackBuildNumber : value;
  }

  static String get latestVersion {
    final value = _readString(
      'latest_version',
      () => FirebaseRemoteConfig.instance.getString('latest_version'),
      fallbackAppVersion,
    ).trim();
    return value.isEmpty ? minVersion : value;
  }

  static bool get forceUpdateFlag => _readBool(
        'force_update',
        () => FirebaseRemoteConfig.instance.getBool('force_update'),
        false,
      );

  static String? get updateTitle {
    final value = _readString(
      'update_title',
      () => FirebaseRemoteConfig.instance.getString('update_title'),
      '',
    ).trim();
    return value.isEmpty ? null : value;
  }

  static String? get updateMessage {
    final value = _readString(
      'update_message',
      () => FirebaseRemoteConfig.instance.getString('update_message'),
      '',
    ).trim();
    return value.isEmpty ? null : value;
  }

  static bool get isAnnouncementEnabled => _readBool(
        'announcement_enabled',
        () => false,
        false,
      );

  static String get announcementTitle => _readString(
        'announcement_title',
        () => '',
        '',
      ).trim();

  static String get announcementMessage => _readString(
        'announcement_message',
        () => '',
        '',
      ).trim();

  static String get awardEventMode => _readString(
        'award_event_mode',
        () => FirebaseRemoteConfig.instance.getString('award_event_mode'),
        'auto',
      ).trim();

  static bool get isUpdateRequired => gateNotifier.value.isForceUpdate;

  static Future<void> _loadInstalledVersion() async {
    if (kIsWeb) return;
    try {
      final info = await _appInfoChannel.invokeMapMethod<String, dynamic>(
        'getAppVersion',
      );
      if (info != null) {
        final rawVer = (info['versionName'] ?? '').toString().trim();
        final rawBuild = info['buildNumber'];
        if (rawVer.isNotEmpty) {
          _installedVersion = rawVer;
        }
        if (rawBuild is num && rawBuild.toInt() > 0) {
          _installedBuildNumber = rawBuild.toInt();
        }
      }
    } catch (e) {
      debugPrint('Failed reading native version, using fallback: $e');
    }
  }

  static RemoteConfigSettings _defaultConfigSettings() {
    return RemoteConfigSettings(
      fetchTimeout: const Duration(seconds: 6),
      minimumFetchInterval:
          kDebugMode ? const Duration(seconds: 30) : const Duration(minutes: 10),
    );
  }

  static void _loadCachedLiveOverrides() {
    try {
      if (!Hive.isBoxOpen('api_cache')) return;
      final raw = Hive.box('api_cache').get(_liveCacheKey);
      if (raw is Map) {
        _liveOverrides = Map<String, dynamic>.from(raw);
      }
    } catch (_) {}
  }

  static void _persistCachedLiveOverrides(Map<String, dynamic> rawMap) {
    try {
      if (!Hive.isBoxOpen('api_cache')) return;
      final jsonSafe = <String, dynamic>{};
      rawMap.forEach((k, v) {
        if (v is Timestamp) {
          jsonSafe[k] = v.toDate().toIso8601String();
        } else if (v is FieldValue) {
          // skip sentinel
        } else {
          jsonSafe[k] = v;
        }
      });
      Hive.box('api_cache').put(_liveCacheKey, jsonSafe);
    } catch (_) {}
  }

  static void _applyFirestoreDocData(Map<String, dynamic>? rawData) {
    if (rawData == null) {
      _liveOverrides = <String, dynamic>{};
      try {
        if (Hive.isBoxOpen('api_cache')) {
          Hive.box('api_cache').delete(_liveCacheKey);
        }
      } catch (_) {}
    } else {
      final clean = <String, dynamic>{};
      rawData.forEach((k, v) {
        if (v is Timestamp) {
          clean[k] = v.toDate().toIso8601String();
        } else {
          clean[k] = v;
        }
      });
      _liveOverrides = clean;
      _persistCachedLiveOverrides(clean);
    }
    _syncStateFromConfig();
  }

  static void _syncStateFromConfig({bool isChecking = false}) {
    final ylnimeUrl = _readString(
      'ylnime_api_base_url',
      () => FirebaseRemoteConfig.instance.getString('ylnime_api_base_url'),
      _defaultApiUrl,
    );
    _baseUrl = _normalizeBaseUrl(ylnimeUrl);

    gateNotifier.value = evaluateGateState(
      maintenance: isMaintenance,
      currentVersion: _installedVersion,
      currentBuildNumber: _installedBuildNumber,
      minVersion: minVersion,
      minBuildNumber: minBuildNumber,
      latestVersion: latestVersion,
      forceUpdateFlag: forceUpdateFlag,
      updateLink: updateLink,
      maintenanceTitle: maintenanceTitle,
      maintenanceReason: maintenanceReason,
      maintenanceStartDate: maintenanceStartDate,
      maintenanceEndDate: maintenanceEndDate,
      maintenanceDurationMinutes: maintenanceDurationMinutes,
      updateTitle: updateTitle,
      updateMessage: updateMessage,
      newFeatures: newFeatures,
      isChecking: isChecking,
    );

    announcementNotifier.value = AnnouncementState(
      enabled: isAnnouncementEnabled,
      title: announcementTitle,
      message: announcementMessage,
    );
  }

  static Future<void> init({bool waitForFetch = true}) async {
    await _loadInstalledVersion();
    _loadCachedLiveOverrides();
    _restoreCachedAdminSession();

    if (!kIsWeb) {
      try {
        final remoteConfig = FirebaseRemoteConfig.instance;
        await remoteConfig.setDefaults({
          'ylnime_api_base_url': _defaultApiUrl,
          'api_base_url': _defaultApiUrl,
          'maintenance': false,
          'update_link': defaultUpdateLink,
          'share_award_url': defaultShareAwardUrl,
          'award_event_mode': 'auto',
          'award_event_year': 0,
          'maintenance_start_date': '',
          'maintenance_end_date': '',
          'maintenance_reason':
              'Aplikasi sedang dalam tahap pemeliharaan untuk meningkatkan performa dan keamanan layanan.',
          'new_features': '[]',
          'maintenance_title': '',
          'maintenance_duration_minutes': 0,
          'min_version': fallbackAppVersion,
          'min_build_number': fallbackBuildNumber,
          'latest_version': fallbackAppVersion,
          'force_update': false,
          'update_title': 'Pembaruan Wajib Tersedia',
          'update_message':
              'Demi keamanan akun dan kelancaran streaming, silakan perbarui Nimexx ke versi terbaru untuk melanjutkan.',
        });

        await remoteConfig.setConfigSettings(_defaultConfigSettings());
        _isInitialized = true;
        _syncStateFromConfig();
        _attachRealtimeListener();
      } catch (e) {
        debugPrint('Gagal inisialisasi Remote Config: $e');
      }
    } else {
      _syncStateFromConfig();
    }

    _attachLiveFirestoreListener();

    if (waitForFetch) {
      await refreshInBackground();
    }
  }

  static void _attachLiveFirestoreListener() {
    try {
      _authWatchSub ??= FirebaseAuth.instance.authStateChanges().listen((user) {
        if (user == null) {
          setAdminSession(false);
        } else {
          _subscribeLiveDoc();
          unawaited(_verifyAdminRoleForUser(user));
        }
      });
      _subscribeLiveDoc();
      final current = FirebaseAuth.instance.currentUser;
      if (current != null) {
        unawaited(_verifyAdminRoleForUser(current));
      }
    } catch (_) {}
  }

  static void _subscribeLiveDoc() {
    try {
      _liveConfigSub?.cancel();
      _liveConfigSub = FirebaseFirestore.instance
          .collection('app_config')
          .doc('global')
          .snapshots()
          .listen(
        (snap) {
          if (snap.exists) {
            _applyFirestoreDocData(snap.data());
          }
        },
        onError: (Object err) {
          debugPrint('Live app_config listener skipped: $err');
        },
        cancelOnError: false,
      );
    } catch (_) {}
  }

  static void _attachRealtimeListener() {
    if (kIsWeb || _configUpdateSub != null) return;
    try {
      _configUpdateSub =
          FirebaseRemoteConfig.instance.onConfigUpdated.listen(
        (event) async {
          try {
            await FirebaseRemoteConfig.instance.activate();
            _syncStateFromConfig();
          } catch (e) {
            debugPrint('Realtime activate error: $e');
          }
        },
        onError: (Object error) {
          debugPrint('Realtime Remote Config listener error: $error');
        },
        cancelOnError: false,
      );
    } catch (e) {
      debugPrint('Realtime Remote Config unavailable: $e');
    }
  }

  static Future<void> _fetchFirestoreLiveConfigOnce({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('global')
          .get()
          .timeout(timeout);
      if (snap.exists) {
        _applyFirestoreDocData(snap.data());
      }
    } catch (_) {}
  }

  static Future<void> refreshInBackground() async {
    await Future.wait([
      _fetchFirestoreLiveConfigOnce(),
      () async {
        if (kIsWeb || !_isInitialized) return;
        try {
          await FirebaseRemoteConfig.instance
              .fetchAndActivate()
              .timeout(const Duration(seconds: 6));
          _syncStateFromConfig();
        } catch (e) {
          debugPrint('Remote Config refresh skipped: $e');
        }
      }(),
    ]);
  }

  /// Syncs gate status right during startup splash with a tight timeout.
  static Future<void> syncGateOnLaunch({
    Duration timeout = const Duration(milliseconds: 1800),
  }) {
    if (_launchSyncFuture != null) return _launchSyncFuture!;

    _launchSyncFuture = () async {
      try {
        await Future.wait([
          _fetchFirestoreLiveConfigOnce(timeout: timeout),
          () async {
            if (kIsWeb || !_isInitialized) return;
            final remoteConfig = FirebaseRemoteConfig.instance;
            await remoteConfig.setConfigSettings(
              RemoteConfigSettings(
                fetchTimeout: timeout,
                minimumFetchInterval: kDebugMode
                    ? const Duration(seconds: 10)
                    : const Duration(seconds: 30),
              ),
            );
            await remoteConfig.fetchAndActivate().timeout(timeout);
          }(),
        ]);
        _syncStateFromConfig();
      } catch (e) {
        debugPrint('Launch gate sync fallback to cached/realtime: $e');
      } finally {
        if (!kIsWeb && _isInitialized) {
          try {
            await FirebaseRemoteConfig.instance.setConfigSettings(
              _defaultConfigSettings(),
            );
          } catch (_) {}
        }
        _launchSyncFuture = null;
      }
    }();
    return _launchSyncFuture!;
  }

  /// Forces an immediate server fetch when checking update/maintenance status.
  static Future<bool> forceCheckGate() async {
    gateNotifier.value = gateNotifier.value.copyWith(isChecking: true);
    try {
      await _fetchFirestoreLiveConfigOnce(timeout: const Duration(seconds: 5));
      if (!kIsWeb && _isInitialized) {
        final remoteConfig = FirebaseRemoteConfig.instance;
        await remoteConfig.setConfigSettings(
          RemoteConfigSettings(
            fetchTimeout: const Duration(seconds: 6),
            minimumFetchInterval: Duration.zero,
          ),
        );
        await remoteConfig.fetchAndActivate().timeout(const Duration(seconds: 6));
      }
      _syncStateFromConfig(isChecking: false);
      return true;
    } catch (e) {
      debugPrint('Error force check gate: $e');
      _syncStateFromConfig(isChecking: false);
      return false;
    } finally {
      if (!kIsWeb && _isInitialized) {
        try {
          await FirebaseRemoteConfig.instance.setConfigSettings(
            _defaultConfigSettings(),
          );
        } catch (_) {}
      }
    }
  }

  static Future<void> forceRefresh() => forceCheckGate();

  /// Returns a complete editable snapshot of effective live configuration.
  static Map<String, dynamic> get currentEffectiveSnapshot => {
        'ylnime_api_base_url': _baseUrl,
        'maintenance': isMaintenance,
        'maintenance_title': maintenanceTitle ?? '',
        'maintenance_reason': maintenanceReason ?? '',
        'maintenance_start_date': maintenanceStartDate ?? '',
        'maintenance_end_date': maintenanceEndDate ?? '',
        'maintenance_duration_minutes': maintenanceDurationMinutes ?? 0,
        'force_update': forceUpdateFlag,
        'min_version': minVersion,
        'min_build_number': minBuildNumber,
        'latest_version': latestVersion,
        'update_title': updateTitle ?? '',
        'update_message': updateMessage ?? '',
        'update_link': updateLink,
        'new_features': newFeatures ?? const <String>[],
        'award_event_mode': awardEventMode,
        'award_event_year':
            _liveOverrides['award_event_year'] is num
                ? (_liveOverrides['award_event_year'] as num).toInt()
                : 0,
        'share_award_url': shareAwardUrl,
        'announcement_enabled': isAnnouncementEnabled,
        'announcement_title': announcementTitle,
        'announcement_message': announcementMessage,
        'updatedAt': (_liveOverrides['updatedAt'] ?? '').toString(),
        'updatedBy': (_liveOverrides['updatedBy'] ?? '').toString(),
      };

  /// Persists live app settings from the Admin Panel to Firestore `app_config/global`,
  /// propagating in real time to all connected clients without editing Firebase Console.
  static Future<void> saveAdminConfig(Map<String, dynamic> input) async {
    final user = FirebaseAuth.instance.currentUser;
    final cleanUrl = _normalizeBaseUrl(
      (input['ylnime_api_base_url'] ?? _defaultApiUrl).toString(),
    );
    final rawFeatures = input['new_features'];
    final List<String> featuresList = rawFeatures is List
        ? rawFeatures
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : rawFeatures is String
            ? rawFeatures
                .split('\n')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList()
            : const <String>[];

    final modeRaw =
        (input['award_event_mode'] ?? 'auto').toString().trim().toLowerCase();
    final safeAwardMode =
        (modeRaw == 'on' || modeRaw == 'off') ? modeRaw : 'auto';

    final payload = <String, dynamic>{
      'ylnime_api_base_url': cleanUrl,
      'maintenance': input['maintenance'] == true,
      'maintenance_title': (input['maintenance_title'] ?? '').toString().trim(),
      'maintenance_reason':
          (input['maintenance_reason'] ?? '').toString().trim(),
      'maintenance_start_date':
          (input['maintenance_start_date'] ?? '').toString().trim(),
      'maintenance_end_date':
          (input['maintenance_end_date'] ?? '').toString().trim(),
      'maintenance_duration_minutes':
          (input['maintenance_duration_minutes'] as num?)?.toInt() ?? 0,
      'force_update': input['force_update'] == true,
      'min_version':
          (input['min_version'] ?? fallbackAppVersion).toString().trim(),
      'min_build_number':
          (input['min_build_number'] as num?)?.toInt() ?? fallbackBuildNumber,
      'latest_version':
          (input['latest_version'] ?? fallbackAppVersion).toString().trim(),
      'update_title': (input['update_title'] ?? '').toString().trim(),
      'update_message': (input['update_message'] ?? '').toString().trim(),
      'update_link': sanitizeUpdateUrl(
        input['update_link']?.toString(),
        fallback: defaultUpdateLink,
      ),
      'new_features': featuresList,
      'award_event_mode': safeAwardMode,
      'award_event_year':
          (input['award_event_year'] as num?)?.toInt() ?? 0,
      'share_award_url': sanitizeUpdateUrl(
        input['share_award_url']?.toString(),
        fallback: defaultShareAwardUrl,
      ),
      'announcement_enabled': input['announcement_enabled'] == true,
      'announcement_title':
          (input['announcement_title'] ?? '').toString().trim(),
      'announcement_message':
          (input['announcement_message'] ?? '').toString().trim(),
      'updatedBy': user?.email ?? user?.uid ?? 'admin',
      'updatedAt': FieldValue.serverTimestamp(),
    };

    await FirebaseFirestore.instance
        .collection('app_config')
        .doc('global')
        .set(payload, SetOptions(merge: true));

    final localCopy = Map<String, dynamic>.from(payload)
      ..['updatedAt'] = DateTime.now().toIso8601String();
    _applyFirestoreDocData(localCopy);
  }

  /// Clears live Firestore overrides so Firebase Remote Config / defaults take over.
  static Future<void> resetAdminConfig() async {
    await FirebaseFirestore.instance
        .collection('app_config')
        .doc('global')
        .delete();
    _applyFirestoreDocData(null);
  }

  static Map<String, dynamic> get maintenanceData {
    return {
      'is_maintenance': isMaintenance,
      'is_update_required': isUpdateRequired,
      'current_version': _installedVersion,
      'current_build_number': _installedBuildNumber,
      'min_version': minVersion,
      'min_build_number': minBuildNumber,
      'latest_version': latestVersion,
      'update_link': updateLink,
      'start_date': maintenanceStartDate,
      'end_date': maintenanceEndDate,
      'reason': maintenanceReason,
      'new_features': newFeatures,
      'title': maintenanceTitle,
      'duration_minutes': maintenanceDurationMinutes,
    };
  }
}
