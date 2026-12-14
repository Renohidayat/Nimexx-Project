import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dart_cast/dart_cast.dart';
import 'package:flutter/foundation.dart';

import '../helper/stream_url_guard.dart';
import 'cast_relay_models.dart';
import 'device_cast_bridge.dart';

/// Cross-device casting & local Wi-Fi relay server.
///
/// Supports two complementary modes on Android/Desktop:
/// 1. LAN Web Receiver (`HttpServer` + QR + two-way remote sync) for any Smart TV
///    browser, Laptop/PC, tablet, or secondary phone on the same Wi-Fi/Hotspot.
/// 2. Native Cast devices (`Chromecast`, `DLNA`, `AirPlay`) via `dart_cast`.
class CastRelayService extends ChangeNotifier {
  CastRelayService._();
  static final CastRelayService instance = CastRelayService._();

  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  final Random _random = Random.secure();

  CastRelayState _state = const CastRelayState();
  CastRelayState get state => _state;
  bool get isSupported => true;

  HttpServer? _server;
  HttpClient? _httpClient;
  String? _sessionToken;
  CastMediaPayload? _activeMedia;

  // Two-way LAN Web Remote sync state
  int _cmdSeq = 0;
  int _reloadSeq = 0;
  String? _pendingCmd; // 'play' | 'pause' | 'seek'
  int _pendingSeekSec = 0;
  final Map<String, ({DateTime seenAt, String label})> _activeViewers = {};
  Timer? _viewerPruneTimer;

  // Native cast discovery & active session (`dart_cast`)
  CastService? _castService;
  StreamSubscription<List<CastDevice>>? _discoverySub;
  StreamSubscription<SessionState>? _sessionStateSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;

  void _emit(CastRelayState next) {
    _state = next;
    notifyListeners();
  }

  HttpClient _getClient() {
    final existing = _httpClient;
    if (existing != null) return existing;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..idleTimeout = const Duration(seconds: 15)
      ..maxConnectionsPerHost = 6;
    _httpClient = client;
    return client;
  }

  String _generateToken() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(12, (_) => chars[_random.nextInt(chars.length)]).join();
  }

  Future<String?> resolveLocalIp() async {
    final nativeIp = await DeviceCastBridge.instance.getLocalIpAddress();
    if (nativeIp != null && nativeIp.isNotEmpty) return nativeIp;

    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      String? best;
      for (final iface in interfaces) {
        final lower = iface.name.toLowerCase();
        // Skip cellular, VPN tunnels, and Apple peer-to-peer interfaces so LAN QR
        // cast selects the active Wi-Fi/Hotspot interface (e.g. en0 / bridge100).
        if (lower.startsWith('pdp_ip') ||
            lower.startsWith('utun') ||
            lower.startsWith('awdl') ||
            lower.startsWith('llw') ||
            lower.startsWith('ipsec')) {
          continue;
        }
        for (final addr in iface.addresses) {
          if (addr.isLoopback || addr.isLinkLocal) continue;
          final ip = addr.address;
          best ??= ip;
          if (lower == 'en0' ||
              lower == 'bridge100' ||
              ip.startsWith('192.168.') ||
              ip.startsWith('10.') ||
              lower.startsWith('wlan') ||
              lower.startsWith('ap') ||
              lower.startsWith('swlan')) {
            return ip;
          }
        }
      }
      return best;
    } catch (_) {
      return null;
    }
  }

  Future<HttpServer> _ensureServer() async {
    final existing = _server;
    if (existing != null) return existing;
    final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    _server = server;
    server.listen(_handleHttpRequest, onError: (_) {});
    return server;
  }

  /// Starts or refreshes the local Wi-Fi Web Player URL so TV browsers, PCs,
  /// laptops, or other phones on the same Wi-Fi/Hotspot can watch and sync.
  Future<bool> startWebShare(
    CastMediaPayload media, {
    String? hostOverride,
  }) async {
    try {
      final lanIp =
          (hostOverride != null && hostOverride.trim().isNotEmpty)
              ? hostOverride.trim()
              : await resolveLocalIp();
      if (lanIp == null || lanIp.isEmpty) {
        _emit(_state.copyWith(
          errorMessage:
              'Tidak menemukan IP Wi-Fi/Hotspot. Pastikan HP terhubung ke Wi-Fi atau mengaktifkan Hotspot.',
        ));
        return false;
      }

      final server = await _ensureServer();
      final bool episodeChanged = _activeMedia?.episodeId != media.episodeId ||
          _activeMedia?.streamUrl != media.streamUrl;
      _activeMedia = media;
      _sessionToken ??= _generateToken();
      if (episodeChanged) {
        _reloadSeq++;
      }
      _startViewerPruneTimer();

      final url = 'http://$lanIp:${server.port}/watch/$_sessionToken';
      _emit(_state.copyWith(
        isWebShareActive: true,
        shareUrl: url,
        localIp: lanIp,
        port: server.port,
        clearError: true,
      ));
      return true;
    } catch (e) {
      _emit(_state.copyWith(
        errorMessage: 'Gagal memulai server berbagi layar lokal: $e',
      ));
      return false;
    }
  }

  Future<void> stopWebShare() async {
    _viewerPruneTimer?.cancel();
    _viewerPruneTimer = null;
    _activeViewers.clear();
    _sessionToken = null;
    final srv = _server;
    _server = null;
    try {
      await srv?.close(force: true);
    } catch (_) {}

    _emit(_state.copyWith(
      isWebShareActive: false,
      clearShareUrl: true,
      viewerCount: 0,
      clearViewerLabel: true,
      isPlayingRemote: _state.connectedNativeDevice != null
          ? _state.isPlayingRemote
          : false,
    ));
  }

  void _startViewerPruneTimer() {
    _viewerPruneTimer?.cancel();
    _viewerPruneTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_state.isWebShareActive) return;
      final cutoff = DateTime.now().subtract(const Duration(seconds: 4));
      final beforeCount = _activeViewers.length;
      _activeViewers.removeWhere((_, entry) => entry.seenAt.isBefore(cutoff));
      if (_activeViewers.length != beforeCount) {
        final label =
            _activeViewers.isEmpty ? null : _activeViewers.values.first.label;
        _emit(_state.copyWith(
          viewerCount: _activeViewers.length,
          viewerLabel: label,
          clearViewerLabel: label == null,
        ));
      }
    });
  }

  CastService _ensureCastService() {
    final existing = _castService;
    if (existing != null) return existing;
    final service = CastService(
      discoveryProviders: [
        ChromecastDiscoveryProvider(),
        DlnaDiscoveryProvider(),
        AirPlayDiscoveryProvider(),
      ],
      sessionFactory: (device) {
        switch (device.protocol) {
          case CastProtocol.chromecast:
            return ChromecastSession(device: device);
          case CastProtocol.dlna:
            return DlnaSession.fromDevice(device);
          case CastProtocol.airplay:
            return AirPlaySession(device);
        }
      },
    );
    _castService = service;
    return service;
  }

  Future<void> startDiscovery({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    stopDiscovery();
    await DeviceCastBridge.instance.acquireMulticastLock();
    final service = _ensureCastService();

    _emit(_state.copyWith(
      isDiscovering: true,
      clearError: true,
    ));

    _discoverySub = service.startDiscovery(timeout: timeout).listen(
      (devices) {
        final mapped = devices
            .map(
              (d) => DiscoveredCastDevice(
                id: d.id,
                name: d.name,
                protocol: _mapProtocol(d.protocol),
                host: d.address.address,
                port: d.port,
                nativeDevice: d,
              ),
            )
            .toList();
        _emit(_state.copyWith(discoveredDevices: mapped));
      },
      onError: (_) {
        _emit(_state.copyWith(isDiscovering: false));
      },
      onDone: () {
        _emit(_state.copyWith(isDiscovering: false));
      },
    );
  }

  void stopDiscovery() {
    _discoverySub?.cancel();
    _discoverySub = null;
    _castService?.stopDiscovery();
    DeviceCastBridge.instance.releaseMulticastLock();
    if (_state.isDiscovering) {
      _emit(_state.copyWith(isDiscovering: false));
    }
  }

  CastTargetProtocol _mapProtocol(CastProtocol p) {
    switch (p) {
      case CastProtocol.chromecast:
        return CastTargetProtocol.chromecast;
      case CastProtocol.dlna:
        return CastTargetProtocol.dlna;
      case CastProtocol.airplay:
        return CastTargetProtocol.airplay;
    }
  }

  Future<bool> connectNativeDevice(
    DiscoveredCastDevice target,
    CastMediaPayload media,
  ) async {
    final raw = target.nativeDevice;
    if (raw is! CastDevice) return false;

    stopDiscovery();
    await _clearSessionListeners();
    _emit(_state.copyWith(isConnecting: true, clearError: true));

    try {
      final service = _ensureCastService();
      final session = await service.connect(raw);
      _activeMedia = media;

      _sessionStateSub = session.stateStream.listen((sState) {
        _emit(_state.copyWith(
          isPlayingRemote: sState == SessionState.playing ||
              sState == SessionState.buffering,
          clearConnectedNative: sState == SessionState.disconnected,
        ));
      });
      _positionSub = session.positionStream.listen((pos) {
        _emit(_state.copyWith(remotePositionSec: pos.inSeconds));
      });
      _durationSub = session.durationStream.listen((dur) {
        if (dur > Duration.zero) {
          _emit(_state.copyWith(remoteDurationSec: dur.inSeconds));
        }
      });

      final castMedia = _buildCastMedia(media);
      await session.loadMedia(castMedia);

      _emit(_state.copyWith(
        connectedNativeDevice: target,
        isConnecting: false,
        isPlayingRemote: true,
        clearError: true,
      ));
      return true;
    } catch (e) {
      _emit(_state.copyWith(
        isConnecting: false,
        clearConnectedNative: true,
        errorMessage: 'Gagal menyambung ke ${target.name}: $e',
      ));
      return false;
    }
  }

  CastMedia _buildCastMedia(CastMediaPayload media) {
    final bool isHls = media.streamType.toLowerCase() == 'hls' ||
        media.streamUrl.toLowerCase().contains('.m3u8');
    final thumbValid =
        media.thumbUrl.startsWith('http://') || media.thumbUrl.startsWith('https://');
    return CastMedia(
      url: media.streamUrl,
      type: isHls ? CastMediaType.hls : CastMediaType.mp4,
      httpHeaders: const {'User-Agent': _userAgent},
      title: '${media.animeTitle} • ${media.episodeTitle}',
      imageUrl: thumbValid ? media.thumbUrl : null,
      startPosition: media.initialPositionSec > 0
          ? Duration(seconds: media.initialPositionSec)
          : null,
    );
  }

  /// Syncs episode/quality changes automatically when Cast is already active.
  Future<void> updateMediaIfActive(CastMediaPayload media) async {
    _activeMedia = media;
    if (_state.isWebShareActive) {
      _reloadSeq++;
      notifyListeners();
    }
    final session = _castService?.activeSession;
    if (session != null && _state.connectedNativeDevice != null) {
      try {
        await session.loadMedia(_buildCastMedia(media));
      } catch (_) {}
    }
  }

  Future<void> remotePlay() async {
    if (_state.isWebShareActive) {
      _cmdSeq++;
      _pendingCmd = 'play';
    }
    final session = _castService?.activeSession;
    if (session != null) {
      try {
        await session.play();
      } catch (_) {}
    }
    _emit(_state.copyWith(isPlayingRemote: true));
  }

  Future<void> remotePause() async {
    if (_state.isWebShareActive) {
      _cmdSeq++;
      _pendingCmd = 'pause';
    }
    final session = _castService?.activeSession;
    if (session != null) {
      try {
        await session.pause();
      } catch (_) {}
    }
    _emit(_state.copyWith(isPlayingRemote: false));
  }

  Future<void> remoteSeekTo(int positionSec) async {
    final safePos = positionSec < 0 ? 0 : positionSec;
    if (_state.isWebShareActive) {
      _cmdSeq++;
      _pendingCmd = 'seek';
      _pendingSeekSec = safePos;
    }
    final session = _castService?.activeSession;
    if (session != null) {
      try {
        await session.seek(Duration(seconds: safePos));
      } catch (_) {}
    }
    _emit(_state.copyWith(remotePositionSec: safePos));
  }

  Future<void> _clearSessionListeners() async {
    await _sessionStateSub?.cancel();
    await _positionSub?.cancel();
    await _durationSub?.cancel();
    _sessionStateSub = null;
    _positionSub = null;
    _durationSub = null;
  }

  Future<void> disconnectAll() async {
    stopDiscovery();
    await _clearSessionListeners();
    final session = _castService?.activeSession;
    if (session != null) {
      try {
        await session.disconnect();
      } catch (_) {}
    }
    await stopWebShare();
    _emit(const CastRelayState());
  }

  // ---------------------------------------------------------------------------
  // Local HTTP Server Handlers (Watch Page, Sync API, Range Video Proxy)
  // ---------------------------------------------------------------------------

  Future<void> _handleHttpRequest(HttpRequest req) async {
    try {
      final token = _sessionToken;
      final media = _activeMedia;
      final segs = req.uri.pathSegments;

      if (token == null || media == null || segs.length < 2 || segs[1] != token) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }

      switch (segs[0]) {
        case 'watch':
          await _serveWatchHtml(req, token, media);
          return;
        case 'stream':
          await _proxyMediaStream(req, media);
          return;
        case 'api':
          if (segs.length >= 3 && segs[2] == 'sync') {
            await _handleSyncApi(req, media);
            return;
          }
          break;
      }

      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    } catch (_) {
      try {
        await req.response.close();
      } catch (_) {}
    }
  }

  Future<void> _serveWatchHtml(
    HttpRequest req,
    String token,
    CastMediaPayload media,
  ) async {
    final safeAnime = _escapeHtml(media.animeTitle);
    final safeEpisode = _escapeHtml(media.episodeTitle);
    final safeQuality = _escapeHtml(media.quality.toUpperCase());
    final bool isHls = media.streamType.toLowerCase() == 'hls' ||
        media.streamUrl.toLowerCase().contains('.m3u8');
    final streamSrc = isHls ? media.streamUrl : '/stream/$token/video.mp4';

    final html = '''
<!DOCTYPE html>
<html lang="id">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>$safeAnime • $safeEpisode — Nimexx TV Cast</title>
  <style>
    :root { color-scheme: dark; }
    * { box-sizing: border-box; margin: 0; padding: 0; }
    body {
      background: #0B0D13;
      color: #F4F5F7;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      min-height: 100vh;
      display: flex;
      flex-direction: column;
    }
    .topbar {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      padding: 14px 20px;
      background: #131620;
      border-bottom: 1px solid rgba(255,255,255,0.08);
    }
    .brand { display: flex; align-items: center; gap: 10px; min-width: 0; }
    .dot { width: 10px; height: 10px; border-radius: 50%; background: #E54B3C; flex-shrink: 0; }
    .title { font-size: 16px; font-weight: 700; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .sub { font-size: 12px; color: #9BA3B4; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .badge {
      padding: 4px 10px;
      border-radius: 999px;
      background: rgba(217,56,41,0.18);
      border: 1px solid rgba(229,75,60,0.45);
      color: #FF8E83;
      font-size: 12px;
      font-weight: 700;
      flex-shrink: 0;
    }
    .stage {
      flex: 1;
      display: flex;
      align-items: center;
      justify-content: center;
      padding: 16px;
      background: radial-gradient(circle at top, #181D2B, #0B0D13 70%);
    }
    video {
      width: 100%;
      max-width: 1280px;
      max-height: 78vh;
      border-radius: 14px;
      background: #000;
      box-shadow: 0 24px 64px rgba(0,0,0,0.65);
    }
    .footer {
      padding: 10px 20px;
      font-size: 12px;
      color: #8E95A5;
      display: flex;
      justify-content: space-between;
      align-items: center;
      background: #10131C;
      border-top: 1px solid rgba(255,255,255,0.06);
    }
    button {
      background: #D93829;
      color: #fff;
      border: none;
      border-radius: 8px;
      padding: 7px 14px;
      font-size: 12px;
      font-weight: 700;
      cursor: pointer;
    }
  </style>
</head>
<body>
  <header class="topbar">
    <div class="brand">
      <div class="dot"></div>
      <div style="min-width:0">
        <div class="title" id="animeTitle">$safeAnime</div>
        <div class="sub" id="episodeTitle">$safeEpisode</div>
      </div>
    </div>
    <div style="display:flex;align-items:center;gap:10px;">
      <span class="badge" id="qualityBadge">$safeQuality</span>
      <button type="button" onclick="toggleFs()">Layar Penuh</button>
    </div>
  </header>

  <main class="stage">
    <video id="player" controls autoplay playsinline></video>
  </main>

  <footer class="footer">
    <span id="syncStatus">Sinkronisasi aktif dengan HP Nimexx</span>
    <span>Kontrol Play / Pause / Seek tersedia dari HP atau langsung di layar ini</span>
  </footer>

  <script>
    const token = ${StreamUrlGuard.safeInlineScriptJson(token)};
    const initialSrc = ${StreamUrlGuard.safeInlineScriptJson(streamSrc)};
    const initialIsHls = ${StreamUrlGuard.safeInlineScriptJson(isHls)};
    const player = document.getElementById('player');
    const initialPos = ${media.initialPositionSec};
    let lastCmdSeq = $_cmdSeq;
    let lastReloadSeq = $_reloadSeq;
    let clientId = Math.random().toString(36).slice(2, 10);
    let soughtInitial = false;
    let hlsInstance = null;

    function attachSource(src, isHlsSource) {
      if (hlsInstance) {
        hlsInstance.destroy();
        hlsInstance = null;
      }
      if (isHlsSource && !player.canPlayType('application/vnd.apple.mpegurl')) {
        if (window.Hls && window.Hls.isSupported()) {
          hlsInstance = new window.Hls();
          hlsInstance.loadSource(src);
          hlsInstance.attachMedia(player);
          return;
        }
        const s = document.createElement('script');
        s.src = 'https://cdn.jsdelivr.net/npm/hls.js@1/dist/hls.min.js';
        s.onload = () => {
          if (window.Hls && window.Hls.isSupported()) {
            hlsInstance = new window.Hls();
            hlsInstance.loadSource(src);
            hlsInstance.attachMedia(player);
          } else {
            player.src = src;
          }
        };
        s.onerror = () => { player.src = src; };
        document.head.appendChild(s);
        return;
      }
      player.src = src;
    }

    attachSource(initialSrc, initialIsHls);

    player.addEventListener('loadedmetadata', () => {
      if (!soughtInitial && initialPos > 2 && isFinite(player.duration) && initialPos < player.duration) {
        soughtInitial = true;
        player.currentTime = initialPos;
      }
    });

    function toggleFs() {
      if (!document.fullscreenElement) {
        player.requestFullscreen?.();
      } else {
        document.exitFullscreen?.();
      }
    }

    async function syncLoop() {
      try {
        const pos = Math.floor(player.currentTime || 0);
        const dur = isFinite(player.duration) ? Math.floor(player.duration || 0) : 0;
        const paused = player.paused ? '1' : '0';
        const res = await fetch('/api/' + token + '/sync?cid=' + encodeURIComponent(clientId) + '&pos=' + pos + '&dur=' + dur + '&paused=' + paused);
        if (!res.ok) return;
        const data = await res.json();

        if (typeof data.reloadSeq === 'number' && data.reloadSeq > lastReloadSeq) {
          lastReloadSeq = data.reloadSeq;
          document.getElementById('animeTitle').textContent = data.animeTitle || '';
          document.getElementById('episodeTitle').textContent = data.episodeTitle || '';
          document.getElementById('qualityBadge').textContent = (data.quality || 'HD').toUpperCase();
          if (data.streamSrc) {
            attachSource(data.streamSrc, !!data.isHls);
            player.play().catch(() => {});
          }
        }

        if (typeof data.cmdSeq === 'number' && data.cmdSeq > lastCmdSeq) {
          lastCmdSeq = data.cmdSeq;
          if (data.cmd === 'play') {
            player.play().catch(() => {});
          } else if (data.cmd === 'pause') {
            player.pause();
          } else if (data.cmd === 'seek' && typeof data.seekSec === 'number') {
            player.currentTime = data.seekSec;
          }
        }
      } catch (_) {}
    }

    setInterval(syncLoop, 900);
    syncLoop();
  </script>
</body>
</html>
''';

    req.response.statusCode = HttpStatus.ok;
    req.response.headers.contentType = ContentType.html;
    req.response.write(html);
    await req.response.close();
  }

  Future<void> _handleSyncApi(HttpRequest req, CastMediaPayload media) async {
    final params = req.uri.queryParameters;
    final remoteIp = req.connectionInfo?.remoteAddress.address ?? 'lan';
    final cid = params['cid'] ?? remoteIp;
    final ua = req.headers.value(HttpHeaders.userAgentHeader) ?? '';
    final friendlyUa = _describeViewerAgent(ua);

    final rawPos = int.tryParse(params['pos'] ?? '') ?? _state.remotePositionSec;
    final rawDur = int.tryParse(params['dur'] ?? '') ?? _state.remoteDurationSec;
    final pos = rawPos.clamp(0, 86400);
    final dur = rawDur.clamp(0, 86400);
    final paused = params['paused'] == '1';

    final viewerKey = '$remoteIp:${cid.length > 32 ? cid.substring(0, 32) : cid}';
    if (!_activeViewers.containsKey(viewerKey) && _activeViewers.length >= 16) {
      final oldestKey = _activeViewers.keys.first;
      _activeViewers.remove(oldestKey);
    }
    _activeViewers[viewerKey] = (seenAt: DateTime.now(), label: friendlyUa);

    final bool shouldNotify = _state.viewerCount != _activeViewers.length ||
        _state.viewerLabel != friendlyUa ||
        _state.remotePositionSec != pos ||
        _state.remoteDurationSec != dur ||
        _state.isPlayingRemote != !paused;

    if (shouldNotify) {
      _emit(_state.copyWith(
        viewerCount: _activeViewers.length,
        viewerLabel: friendlyUa,
        remotePositionSec: pos,
        remoteDurationSec: dur,
        isPlayingRemote: !paused,
      ));
    }

    final bool isHls = media.streamType.toLowerCase() == 'hls' ||
        media.streamUrl.toLowerCase().contains('.m3u8');
    final streamSrc = isHls ? media.streamUrl : '/stream/$_sessionToken/video.mp4';

    req.response.statusCode = HttpStatus.ok;
    req.response.headers.contentType = ContentType.json;
    req.response.headers.set('Cache-Control', 'no-store');
    req.response.write(jsonEncode({
      'cmdSeq': _cmdSeq,
      'cmd': _pendingCmd,
      'seekSec': _pendingSeekSec,
      'reloadSeq': _reloadSeq,
      'streamSrc': streamSrc,
      'isHls': isHls,
      'animeTitle': media.animeTitle,
      'episodeTitle': media.episodeTitle,
      'quality': media.quality,
    }));
    await req.response.close();
  }

  Future<void> _proxyMediaStream(HttpRequest req, CastMediaPayload media) async {
    final method = req.method.toUpperCase();
    if (method != 'GET' && method != 'HEAD') {
      req.response.statusCode = HttpStatus.methodNotAllowed;
      req.response.headers.set(HttpHeaders.allowHeader, 'GET, HEAD');
      await req.response.close();
      return;
    }

    final initialUri = Uri.tryParse(media.streamUrl.trim());
    if (initialUri == null ||
        !(initialUri.scheme == 'http' || initialUri.scheme == 'https') ||
        initialUri.userInfo.isNotEmpty) {
      req.response.statusCode = HttpStatus.badGateway;
      await req.response.close();
      return;
    }

    final client = _getClient();
    final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
    Uri currentUri = initialUri;
    HttpClientResponse? upstreamRes;

    for (int hop = 0; hop < 5; hop++) {
      final upstreamReq = await client.openUrl(method, currentUri);
      upstreamReq.followRedirects = false;
      upstreamReq.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      if (rangeHeader != null && rangeHeader.isNotEmpty) {
        upstreamReq.headers.set(HttpHeaders.rangeHeader, rangeHeader);
      }

      final res = await upstreamReq.close().timeout(const Duration(seconds: 15));
      if (res.isRedirect) {
        await res.drain<void>();
        final loc = res.headers.value(HttpHeaders.locationHeader);
        if (loc == null || loc.isEmpty) {
          req.response.statusCode = HttpStatus.badGateway;
          await req.response.close();
          return;
        }
        final nextUri = currentUri.resolve(loc);
        if (!StreamUrlGuard.isAllowedRedirectTarget(
          initialUri: initialUri,
          targetUri: nextUri,
        )) {
          req.response.statusCode = HttpStatus.forbidden;
          await req.response.close();
          return;
        }
        currentUri = nextUri;
        continue;
      }
      upstreamRes = res;
      break;
    }

    if (upstreamRes == null) {
      req.response.statusCode = HttpStatus.badGateway;
      await req.response.close();
      return;
    }

    req.response.statusCode = upstreamRes.statusCode;
    req.response.bufferOutput = false;
    final contentType = (upstreamRes.headers.value(HttpHeaders.contentTypeHeader) ?? '').toLowerCase();
    final isSafeMediaMime = contentType.contains('video/') ||
        contentType.contains('audio/') ||
        contentType.contains('application/octet-stream') ||
        contentType.contains('mpegurl');
    req.response.headers.set(
      HttpHeaders.contentTypeHeader,
      isSafeMediaMime ? contentType : 'video/mp4',
    );
    req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    final contentRange = upstreamRes.headers.value(HttpHeaders.contentRangeHeader);
    if (contentRange != null) {
      req.response.headers.set(HttpHeaders.contentRangeHeader, contentRange);
    }
    if (upstreamRes.contentLength >= 0) {
      req.response.headers.set(
        HttpHeaders.contentLengthHeader,
        upstreamRes.contentLength,
      );
    }

    if (method == 'HEAD') {
      await upstreamRes.drain<void>();
      await req.response.close();
      return;
    }

    bool clientClosed = false;
    req.response.done.catchError((_) {
      clientClosed = true;
    });

    await for (final chunk in upstreamRes) {
      if (clientClosed) break;
      try {
        req.response.add(chunk);
        await req.response.flush();
      } catch (_) {
        clientClosed = true;
        break;
      }
    }

    try {
      await req.response.close();
    } catch (_) {}
  }

  static String _describeViewerAgent(String ua) {
    final low = ua.toLowerCase();
    if (low.contains('smart-tv') ||
        low.contains('webos') ||
        low.contains('tizen') ||
        low.contains('bravia') ||
        low.contains('android tv') ||
        low.contains('googletv')) {
      return 'Smart TV Browser';
    }
    if (low.contains('windows')) return 'PC / Laptop Windows';
    if (low.contains('macintosh')) return 'Mac / Safari';
    if (low.contains('android')) return 'Perangkat Android Lain';
    if (low.contains('iphone') || low.contains('ipad')) return 'iPhone / iPad';
    return 'Browser Eksternal';
  }

  static String _escapeHtml(String raw) {
    return raw
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
  }
}
