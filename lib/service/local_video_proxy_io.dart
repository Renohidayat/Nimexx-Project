// service/local_video_proxy_io.dart
import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import '../helper/stream_url_guard.dart';

/// Local loopback HTTP range proxy that accelerates single-connection-throttled
/// MP4 streams using parallel HTTP Range chunk fetching, moov-atom prewarming,
/// and a bounded RAM cache.
class LocalVideoProxy {
  LocalVideoProxy._();
  static final LocalVideoProxy instance = LocalVideoProxy._();

  static const int chunkSize = 128 * 1024; // 128 KB per chunk
  static const int prefetchAheadChunks = 8; // Keep ~1 MB read-ahead buffer
  static const int maxPrefetchWorkers = 5; // Reserve bandwidth for active seeks
  static const int maxCachedChunks = 96; // Max ~12 MB RAM per active stream

  HttpServer? _server;
  Future<HttpServer>? _startingServer;
  HttpClient? _httpClient;

  int _nextSessionId = 1;
  final Map<String, _ProxySession> _sessions = {};

  HttpClient _getClient() {
    final existing = _httpClient;
    if (existing != null) return existing;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..idleTimeout = const Duration(seconds: 15)
      ..maxConnectionsPerHost = 10;
    _httpClient = client;
    return client;
  }

  Future<HttpServer> _ensureServer() async {
    final existing = _server;
    if (existing != null) return existing;
    if (_startingServer != null) return _startingServer!;

    _startingServer = HttpServer.bind(InternetAddress.loopbackIPv4, 0).then((srv) {
      _server = srv;
      srv.listen(
        _handleRequest,
        onError: (_) {},
      );
      return srv;
    });

    try {
      return await _startingServer!;
    } finally {
      _startingServer = null;
    }
  }

  /// Probes [upstreamUrl] for HTTP Range support, content length, and whether
  /// the MP4 `moov` atom sits at the start or tail of the file.
  Future<Uri?> prepareStreamUrl(
    String upstreamUrl, {
    Map<String, String> headers = const {},
  }) async {
    final parsed = Uri.tryParse(upstreamUrl.trim());
    if (parsed == null || !(parsed.scheme == 'http' || parsed.scheme == 'https')) {
      return null;
    }

    // Release previous stream sessions so switching quality frees sockets/RAM immediately
    releaseAllSessions();

    try {
      final server = await _ensureServer();
      final client = _getClient();

      final probe = await _probeUpstream(client, parsed, headers);
      if (probe == null || !probe.supportsRanges || probe.totalLength <= 0) {
        return null;
      }

      final sessionId = '${_nextSessionId++}';
      final session = _ProxySession(
        id: sessionId,
        upstreamUri: probe.resolvedUri,
        totalLength: probe.totalLength,
        moovAtStart: probe.moovAtStart,
        headers: headers,
        client: client,
      );
      _sessions[sessionId] = session;

      session.prewarmInitial();

      return Uri.parse(
        'http://127.0.0.1:${server.port}/stream/$sessionId/video.mp4',
      );
    } catch (_) {
      return null;
    }
  }

  void releaseAllSessions() {
    for (final session in _sessions.values) {
      session.dispose();
    }
    _sessions.clear();
  }

  Future<_ProbeResult?> _probeUpstream(
    HttpClient client,
    Uri initialUri,
    Map<String, String> headers,
  ) async {
    Uri currentUri = initialUri;
    var hopHeaders = headers;
    for (int hops = 0; hops < 5; hops++) {
      final req = await client.getUrl(currentUri);
      req.followRedirects = false;
      hopHeaders.forEach((k, v) => req.headers.set(k, v));
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-63');

      final res = await req.close().timeout(const Duration(seconds: 6));

      if (res.isRedirect) {
        await res.drain<void>();
        final loc = res.headers.value(HttpHeaders.locationHeader);
        if (loc == null || loc.isEmpty) return null;
        final nextUri = currentUri.resolve(loc);
        if (!StreamUrlGuard.isAllowedRedirectTarget(
          initialUri: initialUri,
          targetUri: nextUri,
        )) {
          return null;
        }
        hopHeaders = StreamUrlGuard.headersForHop(
          baseHeaders: hopHeaders,
          previousUri: currentUri,
          nextUri: nextUri,
        );
        currentUri = nextUri;
        continue;
      }

      if (res.statusCode == HttpStatus.partialContent) {
        final contentRange = res.headers.value(HttpHeaders.contentRangeHeader) ?? '';
        final total = _parseTotalFromContentRange(contentRange);
        final headBuilder = BytesBuilder(copy: false);
        await for (final chunk in res) {
          if (headBuilder.length < 64) {
            headBuilder.add(chunk);
          }
        }
        if (total > 0) {
          return _ProbeResult(
            resolvedUri: currentUri,
            totalLength: total,
            supportsRanges: true,
            moovAtStart: _hasMoovNearHead(headBuilder.takeBytes()),
          );
        }
      } else {
        await res.drain<void>();
      }

      return null;
    }
    return null;
  }

  /// Detects fast-start MP4s (`ftyp` followed immediately by `moov`).
  /// Many anime sources place `moov` after `mdat` at the end of the file.
  static bool _hasMoovNearHead(Uint8List head) {
    if (head.length < 16) return true;
    int offset = 0;
    for (int i = 0; i < 4 && offset + 8 <= head.length; i++) {
      final size = (head[offset] << 24) |
          (head[offset + 1] << 16) |
          (head[offset + 2] << 8) |
          head[offset + 3];
      final tag = String.fromCharCodes(head.sublist(offset + 4, offset + 8));
      if (tag == 'moov') return true;
      if (tag == 'mdat') return false;
      if (size < 8) break;
      offset += size;
    }
    return false;
  }

  int _parseTotalFromContentRange(String header) {
    final slashIdx = header.lastIndexOf('/');
    if (slashIdx == -1) return -1;
    final rawTotal = header.substring(slashIdx + 1).trim();
    if (rawTotal == '*') return -1;
    return int.tryParse(rawTotal) ?? -1;
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      final segments = req.uri.pathSegments;
      if (segments.length < 2 || segments[0] != 'stream') {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }

      final session = _sessions[segments[1]];
      if (session == null || session.disposed) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }

      final total = session.totalLength;
      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      int start = 0;
      int end = total - 1;
      bool isRange = false;

      if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
        isRange = true;
        final spec = rangeHeader.substring(6).split(',').first.trim();
        final dash = spec.indexOf('-');
        if (dash != -1) {
          final startStr = spec.substring(0, dash).trim();
          final endStr = spec.substring(dash + 1).trim();
          if (startStr.isEmpty && endStr.isNotEmpty) {
            final suffix = int.tryParse(endStr) ?? 0;
            start = (total - suffix).clamp(0, total - 1);
          } else {
            start = int.tryParse(startStr) ?? 0;
            end = endStr.isNotEmpty
                ? (int.tryParse(endStr) ?? (total - 1))
                : (total - 1);
          }
        }
      }

      if (start < 0 || start >= total || end < start) {
        req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
        await req.response.close();
        return;
      }
      if (end >= total) end = total - 1;

      final responseLength = end - start + 1;
      req.response.bufferOutput = false;
      req.response.statusCode =
          isRange ? HttpStatus.partialContent : HttpStatus.ok;
      req.response.headers.set(HttpHeaders.contentTypeHeader, 'video/mp4');
      req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      req.response.headers.set(HttpHeaders.contentLengthHeader, responseLength);
      req.response.headers.set(HttpHeaders.connectionHeader, 'close');
      if (isRange) {
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/$total',
        );
      }

      if (req.method.toUpperCase() == 'HEAD') {
        await req.response.close();
        return;
      }

      bool clientClosed = false;
      req.response.done.catchError((_) {
        clientClosed = true;
      });

      int cursor = start;
      while (cursor <= end && !session.disposed && !clientClosed) {
        final chunkIndex = cursor ~/ chunkSize;
        final chunkData = await session.getChunk(chunkIndex);
        if (chunkData == null || session.disposed || clientClosed) {
          break;
        }

        final chunkStart = chunkIndex * chunkSize;
        final sliceStart = cursor - chunkStart;
        final remainingInReq = end - cursor + 1;
        final availableInChunk = chunkData.length - sliceStart;
        final take =
            remainingInReq < availableInChunk ? remainingInReq : availableInChunk;

        if (take <= 0) break;

        final slice = (sliceStart == 0 && take == chunkData.length)
            ? chunkData
            : Uint8List.sublistView(chunkData, sliceStart, sliceStart + take);

        req.response.add(slice);
        await req.response.flush();
        cursor += take;
      }

      await req.response.close();
    } catch (_) {
      try {
        await req.response.close();
      } catch (_) {}
    }
  }
}

class _ProbeResult {
  final Uri resolvedUri;
  final int totalLength;
  final bool supportsRanges;
  final bool moovAtStart;

  _ProbeResult({
    required this.resolvedUri,
    required this.totalLength,
    required this.supportsRanges,
    required this.moovAtStart,
  });
}

class _ProxySession {
  final String id;
  final Uri upstreamUri;
  final int totalLength;
  final bool moovAtStart;
  final Map<String, String> headers;
  final HttpClient client;
  late final int totalChunks =
      (totalLength + LocalVideoProxy.chunkSize - 1) ~/ LocalVideoProxy.chunkSize;

  final LinkedHashMap<int, Uint8List> _cache = LinkedHashMap<int, Uint8List>();
  final Map<int, Future<Uint8List?>> _inFlight = {};
  final Queue<int> _queue = Queue<int>();
  final Set<int> _queuedSet = {};
  final Set<HttpClientRequest> _activeRequests = {};

  int _activeWorkers = 0;
  bool disposed = false;

  _ProxySession({
    required this.id,
    required this.upstreamUri,
    required this.totalLength,
    required this.moovAtStart,
    required this.headers,
    required this.client,
  });

  void prewarmInitial() {
    if (moovAtStart || totalChunks <= 6) {
      _schedulePrefetch(0, count: 5);
      return;
    }
    // Warm chunk 0 (`ftyp` + offsets) and the tail chunks where `moov` lives
    _schedulePrefetch(0, count: 1);
    final tailStart = (totalChunks - 5).clamp(1, totalChunks);
    _schedulePrefetch(tailStart, count: 5);
  }

  Future<Uint8List?> getChunk(int chunkIndex) async {
    if (disposed || chunkIndex < 0 || chunkIndex >= totalChunks) return null;

    final cached = _cache.remove(chunkIndex);
    if (cached != null) {
      _cache[chunkIndex] = cached; // Refresh LRU position
      _schedulePrefetch(chunkIndex + 1);
      return cached;
    }

    _schedulePrefetch(chunkIndex + 1);

    final pending = _inFlight[chunkIndex];
    if (pending != null) {
      return pending;
    }

    final future = _fetchChunkWithRetry(chunkIndex);
    _inFlight[chunkIndex] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(chunkIndex);
    }
  }

  void _schedulePrefetch(
    int fromIndex, {
    int count = LocalVideoProxy.prefetchAheadChunks,
  }) {
    if (disposed) return;
    final int limit = (fromIndex + count).clamp(0, totalChunks);
    for (int idx = fromIndex; idx < limit; idx++) {
      if (_cache.containsKey(idx) ||
          _inFlight.containsKey(idx) ||
          _queuedSet.contains(idx)) {
        continue;
      }
      _queue.addLast(idx);
      _queuedSet.add(idx);
    }
    _pumpQueue();
  }

  void _pumpQueue() {
    while (!disposed &&
        _activeWorkers < LocalVideoProxy.maxPrefetchWorkers &&
        _queue.isNotEmpty) {
      final idx = _queue.removeFirst();
      _queuedSet.remove(idx);
      if (_cache.containsKey(idx) || _inFlight.containsKey(idx)) continue;

      _activeWorkers++;
      final future = _fetchChunkWithRetry(idx);
      _inFlight[idx] = future;
      future.whenComplete(() {
        _inFlight.remove(idx);
        _activeWorkers--;
        _pumpQueue();
      });
    }
  }

  Future<Uint8List?> _fetchChunkWithRetry(int chunkIndex) async {
    final int start = chunkIndex * LocalVideoProxy.chunkSize;
    final int end = ((start + LocalVideoProxy.chunkSize - 1) < totalLength)
        ? (start + LocalVideoProxy.chunkSize - 1)
        : (totalLength - 1);
    final int expectedLen = end - start + 1;

    for (int attempt = 1; attempt <= 3; attempt++) {
      if (disposed) return null;
      HttpClientRequest? req;
      try {
        req = await client.getUrl(upstreamUri);
        _activeRequests.add(req);
        headers.forEach((k, v) => req!.headers.set(k, v));
        req.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-$end');

        final res = await req.close().timeout(const Duration(seconds: 12));
        _activeRequests.remove(req);
        req = null;

        if (disposed) {
          await res.drain<void>();
          return null;
        }

        if (res.statusCode != HttpStatus.partialContent &&
            !(res.statusCode == HttpStatus.ok &&
                chunkIndex == 0 &&
                totalLength <= LocalVideoProxy.chunkSize)) {
          await res.drain<void>();
          continue;
        }

        final builder = BytesBuilder(copy: false);
        await for (final part in res.timeout(const Duration(seconds: 12))) {
          if (disposed) return null;
          builder.add(part);
        }
        final bytes = builder.takeBytes();
        if (bytes.length < expectedLen) {
          continue;
        }

        _putCache(chunkIndex, bytes);
        return bytes;
      } catch (_) {
        if (req != null) {
          _activeRequests.remove(req);
          try {
            req.abort();
          } catch (_) {}
        }
        if (disposed) return null;
        if (attempt < 3) {
          await Future<void>.delayed(Duration(milliseconds: 200 * attempt));
        }
      }
    }
    return null;
  }

  void _putCache(int chunkIndex, Uint8List bytes) {
    if (disposed) return;
    _cache.remove(chunkIndex);
    _cache[chunkIndex] = bytes;
    while (_cache.length > LocalVideoProxy.maxCachedChunks) {
      _cache.remove(_cache.keys.first);
    }
  }

  void dispose() {
    disposed = true;
    _queue.clear();
    _queuedSet.clear();
    for (final req in _activeRequests.toList()) {
      try {
        req.abort();
      } catch (_) {}
    }
    _activeRequests.clear();
    _cache.clear();
    _inFlight.clear();
  }
}
