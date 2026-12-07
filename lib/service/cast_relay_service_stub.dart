import 'package:flutter/foundation.dart';
import 'cast_relay_models.dart';

/// Web stub where raw sockets / mDNS / SSDP casting aren't available directly.
class CastRelayService extends ChangeNotifier {
  CastRelayService._();
  static final CastRelayService instance = CastRelayService._();

  CastRelayState _state = const CastRelayState();
  CastRelayState get state => _state;

  bool get isSupported => false;

  Future<bool> startWebShare(
    CastMediaPayload media, {
    String? hostOverride,
  }) async {
    _state = _state.copyWith(
      errorMessage:
          'Berbagi layar Wi-Fi lokal hanya tersedia di aplikasi Android/Desktop.',
    );
    notifyListeners();
    return false;
  }

  Future<void> stopWebShare() async {}

  Future<void> startDiscovery({Duration timeout = const Duration(seconds: 10)}) async {}

  void stopDiscovery() {}

  Future<bool> connectNativeDevice(
    DiscoveredCastDevice device,
    CastMediaPayload media,
  ) async =>
      false;

  Future<void> updateMediaIfActive(CastMediaPayload media) async {}

  Future<void> remotePlay() async {}

  Future<void> remotePause() async {}

  Future<void> remoteSeekTo(int positionSec) async {}

  Future<void> disconnectAll() async {}
}
