/// Models for cross-device casting (LAN Web Player + Chromecast/DLNA/AirPlay).
enum CastTargetProtocol {
  browserLan,
  chromecast,
  dlna,
  airplay,
}

class DiscoveredCastDevice {
  final String id;
  final String name;
  final CastTargetProtocol protocol;
  final String host;
  final int port;
  final Object? nativeDevice;

  const DiscoveredCastDevice({
    required this.id,
    required this.name,
    required this.protocol,
    required this.host,
    required this.port,
    this.nativeDevice,
  });

  String get protocolLabel {
    switch (protocol) {
      case CastTargetProtocol.browserLan:
        return 'Browser TV / PC';
      case CastTargetProtocol.chromecast:
        return 'Google Cast / TV';
      case CastTargetProtocol.dlna:
        return 'Smart TV (DLNA)';
      case CastTargetProtocol.airplay:
        return 'AirPlay TV';
    }
  }
}

class CastMediaPayload {
  final String episodeId;
  final String episodeTitle;
  final String animeTitle;
  final String thumbUrl;
  final String streamUrl;
  final String streamType; // 'mp4', 'hls', 'pixeldrain', 'unknown'
  final String quality;
  final int initialPositionSec;

  const CastMediaPayload({
    required this.episodeId,
    required this.episodeTitle,
    required this.animeTitle,
    required this.thumbUrl,
    required this.streamUrl,
    this.streamType = 'mp4',
    this.quality = 'HD',
    this.initialPositionSec = 0,
  });
}

class CastRelayState {
  final bool isWebShareActive;
  final String? shareUrl;
  final String? localIp;
  final int? port;
  final int viewerCount;
  final String? viewerLabel;
  final DiscoveredCastDevice? connectedNativeDevice;
  final bool isDiscovering;
  final bool isConnecting;
  final bool isPlayingRemote;
  final int remotePositionSec;
  final int remoteDurationSec;
  final List<DiscoveredCastDevice> discoveredDevices;
  final String? errorMessage;

  const CastRelayState({
    this.isWebShareActive = false,
    this.shareUrl,
    this.localIp,
    this.port,
    this.viewerCount = 0,
    this.viewerLabel,
    this.connectedNativeDevice,
    this.isDiscovering = false,
    this.isConnecting = false,
    this.isPlayingRemote = false,
    this.remotePositionSec = 0,
    this.remoteDurationSec = 0,
    this.discoveredDevices = const [],
    this.errorMessage,
  });

  bool get isAnyCastActive =>
      isWebShareActive || connectedNativeDevice != null;

  CastRelayState copyWith({
    bool? isWebShareActive,
    String? shareUrl,
    bool clearShareUrl = false,
    String? localIp,
    int? port,
    int? viewerCount,
    String? viewerLabel,
    bool clearViewerLabel = false,
    DiscoveredCastDevice? connectedNativeDevice,
    bool clearConnectedNative = false,
    bool? isDiscovering,
    bool? isConnecting,
    bool? isPlayingRemote,
    int? remotePositionSec,
    int? remoteDurationSec,
    List<DiscoveredCastDevice>? discoveredDevices,
    String? errorMessage,
    bool clearError = false,
  }) {
    return CastRelayState(
      isWebShareActive: isWebShareActive ?? this.isWebShareActive,
      shareUrl: clearShareUrl ? null : (shareUrl ?? this.shareUrl),
      localIp: localIp ?? this.localIp,
      port: port ?? this.port,
      viewerCount: viewerCount ?? this.viewerCount,
      viewerLabel:
          clearViewerLabel ? null : (viewerLabel ?? this.viewerLabel),
      connectedNativeDevice: clearConnectedNative
          ? null
          : (connectedNativeDevice ?? this.connectedNativeDevice),
      isDiscovering: isDiscovering ?? this.isDiscovering,
      isConnecting: isConnecting ?? this.isConnecting,
      isPlayingRemote: isPlayingRemote ?? this.isPlayingRemote,
      remotePositionSec: remotePositionSec ?? this.remotePositionSec,
      remoteDurationSec: remoteDurationSec ?? this.remoteDurationSec,
      discoveredDevices: discoveredDevices ?? this.discoveredDevices,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
