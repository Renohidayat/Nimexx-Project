import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import '../model/episode_detail.dart';
import 'anime_service.dart';
import 'intro_skip_service.dart';

/// Detects exact Opening (intro) and Ending (outro) intervals across ANY two
/// MP4 episodes of the same anime series by fetching ONLY the compact `moov`
/// atom (`stsz` + `stts`) via HTTP Range requests and correlating 1-second
/// VBR video frame byte-size signatures without downloading video frames.
class Mp4IntroDetector {
  Mp4IntroDetector({http.Client? client}) : _client = client ?? http.Client();

  static final Mp4IntroDetector instance = Mp4IntroDetector();

  static const String _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';
  static const int _maxMoovBytes = 3600 * 1024;
  static const int _tailProbeBytes = 1800 * 1024;
  static const int _cacheTtlMs = 7 * 24 * 60 * 60 * 1000;

  final http.Client _client;
  final Map<String, Future<({SkipSegment? intro, SkipSegment? outro})>>
      _inflight = {};

  Box? get _box => Hive.isBoxOpen('api_cache') ? Hive.box('api_cache') : null;

  /// Picks the lowest-bitrate direct MP4 stream (`360p` preferred) because its
  /// `moov` header is smallest while retaining identical scene-cut bitrate dynamics.
  static String? pickCompactMp4Url(EpisodeDetail episode) {
    for (final q in const ['360p', '480p', '720p', '1080p']) {
      for (final s in episode.streamsForQuality(q)) {
        if (_isRangeCapableMp4(s)) return s.playableUrl;
      }
    }
    for (final s in episode.orderedPlayableStreams()) {
      if (_isRangeCapableMp4(s)) return s.playableUrl;
    }
    return null;
  }

  static bool _isRangeCapableMp4(StreamLink s) {
    final lower = s.playableUrl.toLowerCase();
    return s.isNativelyPlayable &&
        s.type != 'hls' &&
        !lower.contains('.m3u8') &&
        (lower.startsWith('http://') || lower.startsWith('https://'));
  }

  Future<({SkipSegment? intro, SkipSegment? outro})> detectAgainstSibling({
    required EpisodeDetail episode,
    required String seriesSlug,
    required String episodeId,
  }) {
    if (kIsWeb) {
      return Future.value((intro: null, outro: null));
    }
    final key = '${seriesSlug.trim().toLowerCase()}|${episodeId.trim()}';
    return _inflight.putIfAbsent(key, () async {
      try {
        return await _detectInternal(
          episode: episode,
          seriesSlug: seriesSlug,
          episodeId: episodeId,
        );
      } catch (_) {
        return (intro: null, outro: null);
      } finally {
        _inflight.remove(key);
      }
    });
  }

  Future<({SkipSegment? intro, SkipSegment? outro})> _detectInternal({
    required EpisodeDetail episode,
    required String seriesSlug,
    required String episodeId,
  }) async {
    final normSlug = seriesSlug.trim().toLowerCase().replaceAll('/', '_');
    final normEp = episodeId.trim().replaceAll('/', '_');
    final cacheKey = 'mp4_intro_v3_${normSlug}_$normEp';

    final cached = _box?.get(cacheKey);
    if (cached is Map &&
        cached['exp'] is int &&
        (cached['exp'] as int) > DateTime.now().millisecondsSinceEpoch) {
      final introMap = cached['intro'];
      final outroMap = cached['outro'];
      return (
        intro: introMap is Map ? SkipSegment.fromMap(introMap) : null,
        outro: outroMap is Map ? SkipSegment.fromMap(outroMap) : null,
      );
    }

    final targetUrl = pickCompactMp4Url(episode);
    if (targetUrl == null) return (intro: null, outro: null);

    // Choose a reference sibling episode (prefer previous episode, fallback next)
    final siblingIds = <String>[
      if (episode.prevEpisodeId != null &&
          episode.prevEpisodeId!.trim().isNotEmpty)
        episode.prevEpisodeId!.trim(),
      if (episode.nextEpisodeId != null &&
          episode.nextEpisodeId!.trim().isNotEmpty)
        episode.nextEpisodeId!.trim(),
    ];
    if (siblingIds.isEmpty) return (intro: null, outro: null);

    final epEndpoint =
        seriesSlug.isNotEmpty ? seriesSlug : episode.seriesSlug;
    final targetBinsFuture = _fetchVideo1sBins(targetUrl);
    String? siblingUrl;
    for (final sibId in siblingIds) {
      siblingUrl = await _fetchCompactSiblingUrl(sibId, epEndpoint, targetUrl);
      if (siblingUrl != null) break;
    }

    if (siblingUrl == null) {
      await targetBinsFuture.catchError((_) => null);
      return (intro: null, outro: null);
    }

    final results = await Future.wait<List<int>?>([
      targetBinsFuture,
      _fetchVideo1sBins(siblingUrl),
    ]);

    final targetBins = results[0];
    final refBins = results[1];
    if (targetBins == null ||
        refBins == null ||
        targetBins.length < 150 ||
        refBins.length < 150) {
      return (intro: null, outro: null);
    }

    final detected = await Isolate.run(
      () => _detectInIsolate(targetBins, refBins),
    );

    final intro = detected.opStart != null && detected.opEnd != null
        ? SkipSegment(
            type: SkipSegmentType.intro,
            start: Duration(seconds: detected.opStart!),
            end: Duration(seconds: detected.opEnd!),
            episodeLengthSec: targetBins.length.toDouble(),
            skipTypeRaw: 'mp4_fingerprint',
          )
        : null;
    final outro = detected.edStart != null && detected.edEnd != null
        ? SkipSegment(
            type: SkipSegmentType.outro,
            start: Duration(seconds: detected.edStart!),
            end: Duration(seconds: detected.edEnd!),
            episodeLengthSec: targetBins.length.toDouble(),
            skipTypeRaw: 'mp4_fingerprint',
          )
        : null;

    final hasHits = intro != null || outro != null;
    await _box?.put(cacheKey, {
      'exp': DateTime.now().millisecondsSinceEpoch +
          (hasHits ? _cacheTtlMs : 6 * 60 * 60 * 1000),
      if (intro != null) 'intro': intro.toMap(),
      if (outro != null) 'outro': outro.toMap(),
    });

    return (intro: intro, outro: outro);
  }

  static ({int? opStart, int? opEnd, int? edStart, int? edEnd})
      _detectInIsolate(List<int> targetBins, List<int> refBins) {
    final opEndCap = math.min(480, math.min(targetBins.length, refBins.length));
    final op = discoverSharedSegment(
      targetBins,
      refBins,
      searchStart: 0,
      searchEnd: opEndCap,
    );

    final minLen = math.min(targetBins.length, refBins.length);
    final edStart = math.max(opEndCap, minLen - 340);
    final ed = discoverSharedSegment(
      targetBins,
      refBins,
      searchStart: edStart,
      searchEnd: minLen,
    );

    return (
      opStart: op?.targetStartSec,
      opEnd: op?.targetEndSec,
      edStart: ed?.targetStartSec,
      edEnd: ed?.targetEndSec,
    );
  }

  Future<String?> _fetchCompactSiblingUrl(
    String sibId,
    String epEndpoint,
    String targetUrl,
  ) async {
    try {
      // Request only 360p first so YLnime-API avoids scraping 4 resolutions.
      final sib360 = await AnimeService()
          .fetchEpisodeDetail(
            sibId,
            animeEndpoint: epEndpoint,
            reso: '360p',
          )
          .timeout(const Duration(seconds: 12));
      final url360 = pickCompactMp4Url(sib360);
      if (url360 != null && url360 != targetUrl) return url360;
    } catch (_) {}
    try {
      final sibAny = await AnimeService()
          .fetchEpisodeDetail(sibId, animeEndpoint: epEndpoint)
          .timeout(const Duration(seconds: 12));
      final urlAny = pickCompactMp4Url(sibAny);
      if (urlAny != null && urlAny != targetUrl) return urlAny;
    } catch (_) {}
    return null;
  }

  /// Exposes MP4 `moov` 1-second video bitrate bin extraction for tests.
  @visibleForTesting
  Future<List<int>?> fetchVideo1sBins(String url) => _fetchVideo1sBins(url);

  Future<List<int>?> _fetchVideo1sBins(String url) async {
    try {
      final uri = Uri.parse(url);
      final headMeta = await _fetchRangeWithMeta(uri, 0, 4095);
      if (headMeta == null || headMeta.bytes.length < 16) return null;

      final head = headMeta.bytes;
      int? totalLen = headMeta.totalLength;
      Uint8List? moovBytes;
      int pos = 0;
      bool canJump = false;

      while (pos + 8 <= head.length) {
        final hdr = _parseBoxHeader(
          head,
          pos,
          absOffset: pos,
          totalLen: totalLen,
        );
        if (hdr == null) {
          // Box size==1 extended header straddled the 4KB boundary; resume jump from pos.
          canJump = true;
          break;
        }
        if (hdr.size <= 0) break;
        if (hdr.type == 'moov') {
          if (hdr.size <= 8 || hdr.size > _maxMoovBytes) return null;
          if (pos + hdr.size <= head.length) {
            moovBytes = Uint8List.sublistView(head, pos, pos + hdr.size);
          } else {
            moovBytes =
                (await _fetchRangeWithMeta(uri, pos, pos + hdr.size - 1))
                    ?.bytes;
          }
          break;
        }
        pos += hdr.size;
      }

      // When `mdat` precedes `moov`, `pos` lands right on the next top-level box
      // at the tail; jump across up to 6 boxes instead of scanning blind bytes.
      if (moovBytes == null && (canJump || pos >= head.length)) {
        int jumps = 0;
        while (jumps < 6 && (totalLen == null || pos + 8 <= totalLen)) {
          jumps++;
          final end =
              totalLen != null ? math.min(pos + 63, totalLen - 1) : pos + 63;
          final probe = await _fetchRangeWithMeta(uri, pos, end);
          if (probe == null || probe.bytes.length < 8) break;
          totalLen ??= probe.totalLength;
          final hdr = _parseBoxHeader(
            probe.bytes,
            0,
            absOffset: pos,
            totalLen: totalLen,
          );
          if (hdr == null || hdr.size <= 0) break;
          if (hdr.type == 'moov') {
            if (hdr.size <= 8 || hdr.size > _maxMoovBytes) return null;
            if (hdr.size <= probe.bytes.length) {
              moovBytes = Uint8List.sublistView(probe.bytes, 0, hdr.size);
            } else {
              moovBytes =
                  (await _fetchRangeWithMeta(uri, pos, pos + hdr.size - 1))
                      ?.bytes;
            }
            break;
          }
          pos += hdr.size;
        }
      }

      if (moovBytes == null) {
        totalLen ??= await _fetchContentLength(uri);
        if (totalLen != null && totalLen > 0) {
          final tailStart = math.max(0, totalLen - _tailProbeBytes);
          final tail =
              (await _fetchRangeWithMeta(uri, tailStart, totalLen - 1))?.bytes;
          if (tail != null) {
            final idx = _findSubBytes(tail, const [0x6D, 0x6F, 0x6F, 0x76]);
            if (idx >= 4) {
              final size = _readUint32(tail, idx - 4);
              if (size > 8 &&
                  size <= _maxMoovBytes &&
                  idx - 4 + size <= tail.length) {
                moovBytes = Uint8List.sublistView(tail, idx - 4, idx - 4 + size);
              }
            }
          }
        }
      }

      if (moovBytes == null) return null;
      return parseMoovVideoBins(moovBytes);
    } catch (_) {
      return null;
    }
  }

  static ({String type, int size})? _parseBoxHeader(
    Uint8List buf,
    int offset, {
    int absOffset = 0,
    int? totalLen,
  }) {
    if (offset + 8 > buf.length) return null;
    int size = _readUint32(buf, offset);
    final type = _readAscii4(buf, offset + 4);
    if (size == 1) {
      if (offset + 16 > buf.length) return null;
      size = _readUint64(buf, offset + 8);
    } else if (size == 0 && totalLen != null && totalLen > absOffset) {
      size = totalLen - absOffset;
    }
    return (type: type, size: size);
  }

  Future<int?> _fetchContentLength(Uri uri) async {
    try {
      final headResp = await _client
          .head(uri, headers: const {'User-Agent': _ua})
          .timeout(const Duration(seconds: 8));
      return int.tryParse(headResp.headers['content-length'] ?? '');
    } catch (_) {
      return null;
    }
  }

  Future<({Uint8List bytes, int? totalLength})?> _fetchRangeWithMeta(
    Uri uri,
    int start,
    int end,
  ) async {
    try {
      final res = await _client.get(
        uri,
        headers: {
          'Range': 'bytes=$start-$end',
          'User-Agent': _ua,
        },
      ).timeout(const Duration(seconds: 20));
      if (res.statusCode == 200 || res.statusCode == 206) {
        final cr = res.headers['content-range'] ?? '';
        final m = RegExp(r'/(\d+)$').firstMatch(cr);
        final totalLen = m != null ? int.tryParse(m.group(1)!) : null;
        return (bytes: res.bodyBytes, totalLength: totalLen);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Extracts per-second byte counts for the MP4 video track from raw [moov] bytes.
  @visibleForTesting
  static List<int>? parseMoovVideoBins(Uint8List moovBytes) {
    if (moovBytes.length < 16) return null;
    for (final box in _parseBoxes(moovBytes, 8, moovBytes.length)) {
      if (box.type != 'trak') continue;

      String? hdlrType;
      int timescale = 0;
      final sttsEntries = <(int count, int delta)>[];
      List<int> sampleSizes = const [];

      void walkTrak(int start, int end) {
        for (final sub in _parseBoxes(moovBytes, start, end)) {
          if (sub.type == 'mdia' || sub.type == 'minf' || sub.type == 'stbl') {
            walkTrak(sub.dataStart, sub.end);
          } else if (sub.type == 'hdlr' && sub.dataStart + 12 <= sub.end) {
            hdlrType = _readAscii4(moovBytes, sub.dataStart + 8);
          } else if (sub.type == 'mdhd' && sub.dataStart + 20 <= sub.end) {
            final ver = moovBytes[sub.dataStart];
            if (ver == 0) {
              timescale = _readUint32(moovBytes, sub.dataStart + 12);
            } else if (ver == 1 && sub.dataStart + 28 <= sub.end) {
              timescale = _readUint32(moovBytes, sub.dataStart + 20);
            }
          } else if (sub.type == 'stts' && sub.dataStart + 8 <= sub.end) {
            final cnt = _readUint32(moovBytes, sub.dataStart + 4);
            int p = sub.dataStart + 8;
            final maxEntries = math.min(cnt, (sub.end - p) ~/ 8);
            for (int k = 0; k < maxEntries; k++) {
              sttsEntries.add(
                (_readUint32(moovBytes, p), _readUint32(moovBytes, p + 4)),
              );
              p += 8;
            }
          } else if (sub.type == 'stsz' && sub.dataStart + 12 <= sub.end) {
            final uniform = _readUint32(moovBytes, sub.dataStart + 4);
            final cnt = _readUint32(moovBytes, sub.dataStart + 8);
            if (uniform > 0) {
              sampleSizes = List<int>.filled(cnt, uniform);
            } else {
              int p = sub.dataStart + 12;
              final avail = math.min(cnt, (sub.end - p) ~/ 4);
              final list = List<int>.filled(avail, 0);
              for (int k = 0; k < avail; k++) {
                list[k] = _readUint32(moovBytes, p);
                p += 4;
              }
              sampleSizes = list;
            }
          }
        }
      }

      walkTrak(box.dataStart, box.end);
      if (hdlrType == 'vide' &&
          timescale > 0 &&
          sttsEntries.isNotEmpty &&
          sampleSizes.isNotEmpty) {
        final bins = <int, int>{};
        int tTicks = 0;
        int idx = 0;
        int maxSec = 0;
        for (final (sc, sd) in sttsEntries) {
          for (int k = 0; k < sc; k++) {
            if (idx >= sampleSizes.length) break;
            final sec = tTicks ~/ timescale;
            if (sec > maxSec) maxSec = sec;
            bins[sec] = (bins[sec] ?? 0) + sampleSizes[idx];
            tTicks += sd;
            idx++;
          }
          if (idx >= sampleSizes.length) break;
        }
        return List<int>.generate(maxSec + 1, (s) => bins[s] ?? 0);
      }
    }
    return null;
  }

  /// Discovers a shared ~75–108s sequence between [targetBins] and [refBins]
  /// within `[searchStart, searchEnd)` using coarse-to-fine Z-normalized Pearson
  /// correlation.
  @visibleForTesting
  static ({
    double corr,
    int targetStartSec,
    int targetEndSec,
    int refStartSec,
    int refEndSec,
  })? discoverSharedSegment(
    List<int> targetBins,
    List<int> refBins, {
    required int searchStart,
    required int searchEnd,
    int probeWindow = 32,
    double minRawCorr = 0.84,
  }) {
    final safeStart = math.max(0, searchStart);
    final tEnd = math.min(targetBins.length, searchEnd) - 72;
    final rEnd = math.min(refBins.length, searchEnd) - 72;
    if (tEnd <= safeStart || rEnd <= safeStart) return null;

    final sTarget = _smooth3(targetBins);
    final sRef = _smooth3(refBins);

    final cands = <({double c, int i, int j})>[];
    for (int i = safeStart; i < tEnd; i += 2) {
      for (int j = safeStart; j < rEnd; j += 2) {
        final c = _znormDouble(sTarget, sRef, i, j, probeWindow);
        if (c >= 0.75) {
          cands.add((c: c, i: i, j: j));
        }
      }
    }
    if (cands.isEmpty) return null;
    cands.sort((a, b) => b.c.compareTo(a.c));

    ({
      double corr,
      int targetStartSec,
      int targetEndSec,
      int refStartSec,
      int refEndSec,
    })? best;
    final visited = <int>{};

    final limit = math.min(40, cands.length);
    for (int idx = 0; idx < limit; idx++) {
      final cand = cands[idx];
      final key = (cand.i ~/ 6) * 10000 + (cand.j ~/ 6);
      if (!visited.add(key)) continue;

      int bi = cand.i;
      int bj = cand.j;
      double bc = 0.0;
      for (int di = -3; di <= 3; di++) {
        for (int dj = -3; dj <= 3; dj++) {
          final ii = cand.i + di;
          final jj = cand.j + dj;
          if (ii < safeStart ||
              jj < safeStart ||
              ii > targetBins.length - 75 ||
              jj > refBins.length - 75) {
            continue;
          }
          final w = math.min(86, math.min(targetBins.length - ii, refBins.length - jj));
          final cc = _znormInt(targetBins, refBins, ii, jj, w);
          if (cc > bc) {
            bi = ii;
            bj = jj;
            bc = cc;
          }
        }
      }

      if (bc >= minRawCorr) {
        final maxAvail =
            math.min(targetBins.length - bi, refBins.length - bj);
        int segLen = math.min(84, maxAvail);
        while (segLen < 104 &&
            bi + segLen + 3 <= targetBins.length &&
            bj + segLen + 3 <= refBins.length) {
          final tail6 = _znormInt(
            targetBins,
            refBins,
            bi + segLen - 3,
            bj + segLen - 3,
            6,
          );
          if (tail6 < 0.55) break;
          segLen += 2;
        }
        while (segLen > 70 &&
            bi + segLen <= targetBins.length &&
            bj + segLen <= refBins.length &&
            _znormInt(targetBins, refBins, bi + segLen - 6, bj + segLen - 6, 6) <
                0.45) {
          segLen -= 2;
        }
        while (bi >= safeStart + 2 && bj >= safeStart + 2 && segLen < 106) {
          final head6 = _znormInt(targetBins, refBins, bi - 2, bj - 2, 6);
          if (head6 < 0.60) break;
          bi -= 2;
          bj -= 2;
          segLen += 2;
        }
        if (best == null || bc > best.corr) {
          best = (
            corr: bc,
            targetStartSec: bi,
            targetEndSec: bi + segLen,
            refStartSec: bj,
            refEndSec: bj + segLen,
          );
        }
      }
    }

    return best;
  }

  static List<double> _smooth3(List<int> arr) {
    final n = arr.length;
    if (n < 3) return arr.map((e) => e.toDouble()).toList();
    final out = List<double>.filled(n, 0.0);
    out[0] = (arr[0] + arr[1]) / 2.0;
    for (int i = 1; i < n - 1; i++) {
      out[i] = (arr[i - 1] + arr[i] + arr[i + 1]) / 3.0;
    }
    out[n - 1] = (arr[n - 2] + arr[n - 1]) / 2.0;
    return out;
  }

  static double _znormDouble(
    List<double> a,
    List<double> b,
    int s1,
    int s2,
    int w,
  ) {
    double ma = 0, mb = 0;
    for (int k = 0; k < w; k++) {
      ma += a[s1 + k];
      mb += b[s2 + k];
    }
    ma /= w;
    mb /= w;
    double num = 0, da = 0, db = 0;
    for (int k = 0; k < w; k++) {
      final xa = a[s1 + k] - ma;
      final xb = b[s2 + k] - mb;
      num += xa * xb;
      da += xa * xa;
      db += xb * xb;
    }
    if (da <= 0 || db <= 0) return 0.0;
    return num / math.sqrt(da * db);
  }

  static double _znormInt(
    List<int> a,
    List<int> b,
    int s1,
    int s2,
    int w,
  ) {
    double ma = 0, mb = 0;
    for (int k = 0; k < w; k++) {
      ma += a[s1 + k];
      mb += b[s2 + k];
    }
    ma /= w;
    mb /= w;
    double num = 0, da = 0, db = 0;
    for (int k = 0; k < w; k++) {
      final xa = a[s1 + k] - ma;
      final xb = b[s2 + k] - mb;
      num += xa * xb;
      da += xa * xa;
      db += xb * xb;
    }
    if (da <= 0 || db <= 0) return 0.0;
    return num / math.sqrt(da * db);
  }

  static List<({String type, int dataStart, int end})> _parseBoxes(
    Uint8List buf,
    int start,
    int end,
  ) {
    final out = <({String type, int dataStart, int end})>[];
    int pos = start;
    while (pos + 8 <= end) {
      int size = _readUint32(buf, pos);
      final type = _readAscii4(buf, pos + 4);
      int hdr = 8;
      if (size == 1 && pos + 16 <= end) {
        size = _readUint64(buf, pos + 8);
        hdr = 16;
      } else if (size == 0) {
        size = end - pos;
      }
      if (size < hdr || pos + size > end) break;
      out.add((type: type, dataStart: pos + hdr, end: pos + size));
      pos += size;
    }
    return out;
  }

  static int _readUint32(Uint8List b, int o) =>
      ((b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3]) >>> 0;

  static int _readUint64(Uint8List b, int o) =>
      (_readUint32(b, o) * 0x100000000) + _readUint32(b, o + 4);

  static String _readAscii4(Uint8List b, int o) =>
      String.fromCharCodes(b.sublist(o, o + 4));

  static int _findSubBytes(Uint8List hay, List<int> needle) {
    outer:
    for (int i = 0; i <= hay.length - needle.length; i++) {
      for (int j = 0; j < needle.length; j++) {
        if (hay[i + j] != needle[j]) continue outer;
      }
      return i;
    }
    return -1;
  }
}
