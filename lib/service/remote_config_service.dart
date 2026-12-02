import 'dart:async';
import 'dart:convert';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum AppGateMode {
  none,
  maintenance,
  forceUpdate,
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

  static const MethodChannel _appInfoChannel =
      MethodChannel('com.rennv.nimexxv2/app_info');

  static String _baseUrl = _defaultApiUrl;
  static String _installedVersion = fallbackAppVersion;
  static int _installedBuildNumber = fallbackBuildNumber;
  static bool _isInitialized = false;
  static StreamSubscription<RemoteConfigUpdate>? _configUpdateSub;
  static Future<void>? _launchSyncFuture;

  static final ValueNotifier<AppGateState> gateNotifier =
      ValueNotifier<AppGateState>(AppGateState.none());

  static String get baseUrl => _baseUrl;
  static String get installedVersion => _installedVersion;
  static int get installedBuildNumber => _installedBuildNumber;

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
    if (uri == null || !uri.hasScheme) return fallback;

    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'https' || scheme == 'http') {
      return uri.host.isNotEmpty ? candidate : fallback;
    }
    if (scheme == 'market') {
      return uri.toString().startsWith('market://details')
          ? candidate
          : fallback;
    }
    return fallback;
  }

  /// Parses SemVer strings such as `1.2.3`, `v1.2.3`, or `1.2.3+4` into integer parts.
  static List<int> _parseVersionParts(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first;
    final core = cleaned.split('-').first;
    if (core.isEmpty) return const [0, 0, 0];

    return core.split('.').map((seg) {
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

    final outdated = isVersionOutdated(
      currentVersion: currentVersion,
      currentBuildNumber: currentBuildNumber,
      minVersion: minVersion,
      minBuildNumber: minBuildNumber,
      latestVersion: latestVersion,
      forceUpdateFlag: forceUpdateFlag,
    );

    if (outdated) {
      final resolvedMsg = (updateMessage ?? '').trim().isNotEmpty
          ? updateMessage!.trim()
          : 'Versi aplikasi ini sudah tidak didukung demi keamanan akun dan stabilitas streaming. Silakan unduh versi terbaru untuk melanjutkan.';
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
        reason: resolvedMsg,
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

  static bool get isMaintenance {
    if (kIsWeb) return false;
    final value = FirebaseRemoteConfig.instance.getBool('maintenance');
    debugPrint('isMaintenance: $value');
    return value;
  }

  static String get updateLink {
    if (kIsWeb) return '';
    final value = FirebaseRemoteConfig.instance.getString('update_link');
    return sanitizeUpdateUrl(value);
  }

  static String get shareAwardUrl {
    if (kIsWeb || !_isInitialized) return defaultShareAwardUrl;
    try {
      final value = FirebaseRemoteConfig.instance.getString('share_award_url');
      return sanitizeUpdateUrl(value, fallback: defaultShareAwardUrl);
    } catch (_) {
      return defaultShareAwardUrl;
    }
  }

  /// Determines whether the special Year-End Award Event banner is active.
  ///
  /// Supported Remote Config `award_event_mode` values:
  /// - `'auto'` (default): active every year from Dec 1 through Jan 10.
  /// - `'on'`: forced active at any time via Remote Config.
  /// - `'off'`: hidden on Home (Profile Live Recap stays accessible daily).
  static bool isAwardEventSeason({DateTime? now, String? modeOverride}) {
    String mode = (modeOverride ?? '').trim().toLowerCase();
    if (mode.isEmpty) {
      if (!kIsWeb && _isInitialized) {
        try {
          mode = FirebaseRemoteConfig.instance
              .getString('award_event_mode')
              .trim()
              .toLowerCase();
        } catch (_) {}
      }
      if (mode.isEmpty) mode = 'auto';
    }

    if (mode == 'on' || mode == 'true' || mode == '1') return true;
    if (mode == 'off' || mode == 'false' || mode == '0') return false;

    final current = now ?? DateTime.now();
    return current.month == 12 || (current.month == 1 && current.day <= 10);
  }

  /// Resolves the target recap year (Jan 1-10 still celebrates previous year).
  static int resolveAwardEventYear({DateTime? now, int? overrideYear}) {
    int configuredYear = overrideYear ?? 0;
    if (configuredYear <= 0 && !kIsWeb && _isInitialized) {
      try {
        configuredYear =
            FirebaseRemoteConfig.instance.getInt('award_event_year');
      } catch (_) {}
    }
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
    if (kIsWeb) return null;
    final value = FirebaseRemoteConfig.instance.getString(
      'maintenance_start_date',
    );
    return value.isEmpty ? null : value;
  }

  static String? get maintenanceEndDate {
    if (kIsWeb) return null;
    final value = FirebaseRemoteConfig.instance.getString(
      'maintenance_end_date',
    );
    return value.isEmpty ? null : value;
  }

  static String? get maintenanceReason {
    if (kIsWeb) return null;
    final value = FirebaseRemoteConfig.instance.getString('maintenance_reason');
    return value.isEmpty ? null : value;
  }

  static List<String>? get newFeatures {
    if (kIsWeb) return null;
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
    if (kIsWeb) return null;
    final value = FirebaseRemoteConfig.instance.getString('maintenance_title');
    return value.isEmpty ? null : value;
  }

  static int? get maintenanceDurationMinutes {
    if (kIsWeb) return null;
    final value = FirebaseRemoteConfig.instance.getInt(
      'maintenance_duration_minutes',
    );
    return value == 0 ? null : value;
  }

  static String get minVersion {
    if (kIsWeb) return _installedVersion;
    final value = FirebaseRemoteConfig.instance.getString('min_version').trim();
    return value.isEmpty ? fallbackAppVersion : value;
  }

  static int get minBuildNumber {
    if (kIsWeb) return _installedBuildNumber;
    final value = FirebaseRemoteConfig.instance.getInt('min_build_number');
    return value <= 0 ? fallbackBuildNumber : value;
  }

  static String get latestVersion {
    if (kIsWeb) return _installedVersion;
    final value =
        FirebaseRemoteConfig.instance.getString('latest_version').trim();
    return value.isEmpty ? minVersion : value;
  }

  static bool get forceUpdateFlag {
    if (kIsWeb) return false;
    return FirebaseRemoteConfig.instance.getBool('force_update');
  }

  static String? get updateTitle {
    if (kIsWeb) return null;
    final value = FirebaseRemoteConfig.instance.getString('update_title').trim();
    return value.isEmpty ? null : value;
  }

  static String? get updateMessage {
    if (kIsWeb) return null;
    final value =
        FirebaseRemoteConfig.instance.getString('update_message').trim();
    return value.isEmpty ? null : value;
  }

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

  static void _syncStateFromConfig({bool isChecking = false}) {
    if (kIsWeb) return;
    final remoteConfig = FirebaseRemoteConfig.instance;
    final ylnimeRemoteUrl = remoteConfig.getString('ylnime_api_base_url');
    if (ylnimeRemoteUrl.isNotEmpty) {
      _baseUrl = _normalizeBaseUrl(ylnimeRemoteUrl);
    }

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
  }

  static Future<void> init({bool waitForFetch = true}) async {
    await _loadInstalledVersion();

    if (kIsWeb) {
      debugPrint(
        'Remote Config tidak tersedia di Web. Menggunakan default baseUrl.',
      );
      return;
    }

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

      if (waitForFetch) {
        await refreshInBackground();
      }
    } catch (e) {
      debugPrint('Gagal inisialisasi Remote Config: $e');
    }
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
            debugPrint(
              'Realtime Remote Config activated: ${gateNotifier.value.mode.name}',
            );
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

  static Future<void> refreshInBackground() async {
    if (kIsWeb || !_isInitialized) return;
    try {
      final remoteConfig = FirebaseRemoteConfig.instance;
      await remoteConfig.fetchAndActivate().timeout(const Duration(seconds: 6));
      _syncStateFromConfig();
      debugPrint(
        'Remote Config synced ($_baseUrl, gate=${gateNotifier.value.mode.name}, app=v$_installedVersion+$_installedBuildNumber)',
      );
    } catch (e) {
      debugPrint('Remote Config refresh skipped: $e');
    }
  }

  /// Syncs gate status right during startup splash with a tight timeout.
  static Future<void> syncGateOnLaunch({
    Duration timeout = const Duration(milliseconds: 1800),
  }) {
    if (kIsWeb || !_isInitialized) return Future.value();
    if (_launchSyncFuture != null) return _launchSyncFuture!;

    _launchSyncFuture = () async {
      try {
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
        _syncStateFromConfig();
      } catch (e) {
        debugPrint('Launch gate sync fallback to cached/realtime: $e');
      } finally {
        try {
          await FirebaseRemoteConfig.instance.setConfigSettings(
            _defaultConfigSettings(),
          );
        } catch (_) {}
        _launchSyncFuture = null;
      }
    }();
    return _launchSyncFuture!;
  }

  /// Forces an immediate server fetch when the user checks update/maintenance status.
  static Future<bool> forceCheckGate() async {
    if (kIsWeb) return false;
    gateNotifier.value = gateNotifier.value.copyWith(isChecking: true);
    try {
      final remoteConfig = FirebaseRemoteConfig.instance;
      await remoteConfig.setConfigSettings(
        RemoteConfigSettings(
          fetchTimeout: const Duration(seconds: 6),
          minimumFetchInterval: Duration.zero,
        ),
      );
      await remoteConfig.fetchAndActivate().timeout(const Duration(seconds: 6));
      _syncStateFromConfig(isChecking: false);
      return true;
    } catch (e) {
      debugPrint('Error force check gate: $e');
      _syncStateFromConfig(isChecking: false);
      return false;
    } finally {
      try {
        await FirebaseRemoteConfig.instance.setConfigSettings(
          _defaultConfigSettings(),
        );
      } catch (_) {}
    }
  }

  static Future<void> forceRefresh() => forceCheckGate();

  static Map<String, dynamic> get maintenanceData {
    if (kIsWeb) return {};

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
