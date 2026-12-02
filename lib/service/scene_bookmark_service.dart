import 'package:hive/hive.dart';

/// Represents a user-saved timestamp bookmark inside an anime episode.
class SceneBookmark {
  final String id;
  final String animeEndpoint;
  final String animeTitle;
  final String episodeId;
  final String episodeTitle;
  final int positionMs;
  final String label;
  final int createdAtMs;

  const SceneBookmark({
    required this.id,
    required this.animeEndpoint,
    required this.animeTitle,
    required this.episodeId,
    required this.episodeTitle,
    required this.positionMs,
    required this.label,
    required this.createdAtMs,
  });

  factory SceneBookmark.fromMap(Map<dynamic, dynamic> map) {
    return SceneBookmark(
      id: (map['id'] ?? '').toString(),
      animeEndpoint: (map['animeEndpoint'] ?? '').toString(),
      animeTitle: (map['animeTitle'] ?? '').toString(),
      episodeId: (map['episodeId'] ?? '').toString(),
      episodeTitle: (map['episodeTitle'] ?? '').toString(),
      positionMs: (map['positionMs'] is int)
          ? map['positionMs'] as int
          : int.tryParse((map['positionMs'] ?? 0).toString()) ?? 0,
      label: (map['label'] ?? '').toString(),
      createdAtMs: (map['createdAtMs'] is int)
          ? map['createdAtMs'] as int
          : int.tryParse((map['createdAtMs'] ?? 0).toString()) ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'animeEndpoint': animeEndpoint,
        'animeTitle': animeTitle,
        'episodeId': episodeId,
        'episodeTitle': episodeTitle,
        'positionMs': positionMs,
        'label': label,
        'createdAtMs': createdAtMs,
      };

  String get formattedTimestamp {
    final d = Duration(milliseconds: positionMs);
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
  }
}

/// Persists episode timestamp bookmarks, data-saver preference, and auto-next toggle in Hive.
class SceneBookmarkService {
  SceneBookmarkService._();
  static final SceneBookmarkService instance = SceneBookmarkService._();

  static const String _bookmarksKey = 'scene_bookmarks_v1';
  static const String _dataSaverKey = 'pref_data_saver_v1';
  static const String _autoNextKey = 'pref_auto_next_v1';
  static const String _danmakuEnabledKey = 'pref_danmaku_enabled_v1';

  Box? get _box => Hive.isBoxOpen('api_cache') ? Hive.box('api_cache') : null;

  bool get isDataSaverEnabled => _box?.get(_dataSaverKey, defaultValue: true) == true;
  Future<void> setDataSaverEnabled(bool enabled) async {
    await _box?.put(_dataSaverKey, enabled);
  }

  bool get isAutoNextEnabled => _box?.get(_autoNextKey, defaultValue: true) == true;
  Future<void> setAutoNextEnabled(bool enabled) async {
    await _box?.put(_autoNextKey, enabled);
  }

  bool get isDanmakuEnabled => _box?.get(_danmakuEnabledKey, defaultValue: true) == true;
  Future<void> setDanmakuEnabled(bool enabled) async {
    await _box?.put(_danmakuEnabledKey, enabled);
  }

  List<SceneBookmark> getAllBookmarks() {
    final raw = _box?.get(_bookmarksKey);
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map(SceneBookmark.fromMap)
        .toList()
      ..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
  }

  List<SceneBookmark> getBookmarksForEpisode(String episodeId) {
    final norm = episodeId.trim();
    if (norm.isEmpty) return const [];
    return getAllBookmarks().where((b) => b.episodeId == norm).toList();
  }

  Future<SceneBookmark> addBookmark({
    required String animeEndpoint,
    required String animeTitle,
    required String episodeId,
    required String episodeTitle,
    required Duration position,
    String label = '',
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final cleanLabel = label.trim().isNotEmpty
        ? label.trim()
        : 'Momen ${_formatShort(position)}';
    final entry = SceneBookmark(
      id: '${episodeId}_$now',
      animeEndpoint: animeEndpoint,
      animeTitle: animeTitle,
      episodeId: episodeId,
      episodeTitle: episodeTitle,
      positionMs: position.inMilliseconds,
      label: cleanLabel,
      createdAtMs: now,
    );

    final list = getAllBookmarks().map((e) => e.toMap()).toList();
    list.insert(0, entry.toMap());
    if (list.length > 100) list.removeRange(100, list.length);
    await _box?.put(_bookmarksKey, list);
    return entry;
  }

  Future<void> deleteBookmark(String id) async {
    final list = getAllBookmarks()
        .where((b) => b.id != id)
        .map((b) => b.toMap())
        .toList();
    await _box?.put(_bookmarksKey, list);
  }

  static String _formatShort(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
