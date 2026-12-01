// service/local_video_proxy_stub.dart
import 'dart:async';

/// No-op stub on platforms without `dart:io` (Web).
class LocalVideoProxy {
  LocalVideoProxy._();
  static final LocalVideoProxy instance = LocalVideoProxy._();

  Future<Uri?> prepareStreamUrl(
    String upstreamUrl, {
    Map<String, String> headers = const {},
  }) async =>
      null;

  void releaseAllSessions() {}
}
