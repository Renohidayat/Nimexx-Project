import 'dart:convert';
import 'dart:io';

/// Shared URL and redirect-safety helpers for local HTTP media relay proxies.
class StreamUrlGuard {
  const StreamUrlGuard._();

  static bool isLoopbackOrPrivateHost(String rawHost) {
    final host = rawHost.trim().toLowerCase().replaceAll(RegExp(r'^\[|\]$'), '');
    if (host.isEmpty ||
        host == 'localhost' ||
        host == '::' ||
        host == '::1' ||
        host.endsWith('.localhost') ||
        host.endsWith('.local') ||
        host.endsWith('.internal')) {
      return true;
    }

    if (host.startsWith('fe80:') ||
        host.startsWith('fc') ||
        host.startsWith('fd') ||
        host.startsWith('::ffff:')) {
      return true;
    }

    final addr = InternetAddress.tryParse(host);
    if (addr != null) {
      if (addr.isLoopback || addr.isLinkLocal || addr.isMulticast) {
        return true;
      }
      final bytes = addr.rawAddress;
      if (bytes.length == 4) {
        final a = bytes[0];
        final b = bytes[1];
        if (a == 0 ||
            a == 10 ||
            (a == 100 && b >= 64 && b <= 127) ||
            a == 127 ||
            (a == 169 && b == 254) ||
            (a == 172 && b >= 16 && b <= 31) ||
            (a == 192 && b == 168) ||
            a >= 224) {
          return true;
        }
      }
    }
    return false;
  }

  /// Validates an HTTP/HTTPS redirect target. When [initialUri] points to a
  /// public host, redirects targeting loopback, link-local (e.g. cloud IMDS),
  /// or private LAN addresses are rejected to prevent external-to-internal SSRF.
  static bool isAllowedRedirectTarget({
    required Uri initialUri,
    required Uri targetUri,
  }) {
    final scheme = targetUri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return false;
    if (targetUri.userInfo.isNotEmpty) return false;

    final startedOnLoopback = isLoopbackOrPrivateHost(initialUri.host);
    if (!startedOnLoopback && isLoopbackOrPrivateHost(targetUri.host)) {
      return false;
    }
    return true;
  }

  /// Strips sensitive credentials when redirecting across different authorities.
  static Map<String, String> headersForHop({
    required Map<String, String> baseHeaders,
    required Uri previousUri,
    required Uri nextUri,
  }) {
    final sameOrigin = previousUri.scheme == nextUri.scheme &&
        previousUri.host == nextUri.host &&
        previousUri.port == nextUri.port;
    if (sameOrigin) return baseHeaders;

    final filtered = <String, String>{};
    baseHeaders.forEach((key, value) {
      final lower = key.toLowerCase();
      if (lower == 'cookie' || lower == 'authorization') return;
      filtered[key] = value;
    });
    return filtered;
  }

  /// Encodes a value as JSON safe to embed inside an HTML `<script>` element.
  static String safeInlineScriptJson(Object? value) {
    return jsonEncode(value).replaceAll('<', r'\u003c');
  }
}
