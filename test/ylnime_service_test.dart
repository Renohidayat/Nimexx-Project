import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimexx/model/episode_detail.dart';
import 'package:nimexx/service/anime_service.dart';
import 'package:nimexx/service/cast_relay_service.dart';
import 'package:nimexx/service/favorite_service.dart';
import 'package:nimexx/service/history_service.dart';
import 'package:nimexx/service/local_video_proxy.dart';
import 'package:nimexx/service/remote_config_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  final service = AnimeService(baseUrl: RemoteConfigService.baseUrl);

  test('RemoteConfigService defaults to YLnime-API production URL', () {
    expect(RemoteConfigService.baseUrl, 'https://ylnime-api.vercel.app/api/v1');
    expect(FavoriteService.safeDocId('opm-sub-indo/'), 'opm-sub-indo__');
    expect(FavoriteService.safeDocId('opm-sub-indo/').contains('/'), isFalse);
  });

  test('PlaybackProgress resume threshold and EpisodeDetail stream priority work', () {
    expect(
      const PlaybackProgress(positionMs: 3000, durationMs: 1200000).isResumable,
      isFalse,
    );
    expect(
      const PlaybackProgress(positionMs: 185000, durationMs: 1200000).isResumable,
      isTrue,
    );
    expect(
      const PlaybackProgress(positionMs: 1185000, durationMs: 1200000).isResumable,
      isFalse,
    );

    final parsed = EpisodeDetail.fromJson({
      'title': 'Sample Ep 1',
      'episode_id': 'ep-1',
      'series_slug': 'sample',
      'watch_url': 'https://ylnime.com/?series=sample&episode=ep-1',
      'has_direct_stream': true,
      'preferred_stream': {
        'server': 'Server Utama (s3)',
        'quality': '720p',
        'type': 'mp4',
        'direct': true,
        'url': 'https://s3.animeverse.id/ep1-720.mp4',
      },
      'video_sources': {
        '480p': [
          {
            'server': 'Server Utama (s3)',
            'quality': '480p',
            'type': 'mp4',
            'direct': true,
            'url': 'https://s3.animeverse.id/ep1-480.mp4',
          },
        ],
        '720p': [
          {
            'server': 'Server Utama (s3)',
            'quality': '720p',
            'type': 'mp4',
            'direct': true,
            'url': 'https://s3.animeverse.id/ep1-720.mp4',
          },
          {
            'server': 'Pixeldrain',
            'quality': '720p',
            'type': 'pixeldrain',
            'direct': false,
            'url': 'https://pixeldrain.com/u/test123',
          },
        ],
      },
    });

    expect(parsed.hasDirectStream, isTrue);
    final mobileOrder = parsed.orderedDirectStreams(
      qualityOrder: const ['480p', '360p', '720p', '1080p'],
    );
    expect(mobileOrder.first.quality, '480p');
    expect(mobileOrder.every((s) => s.isDirect), isTrue);

    // Pixeldrain links convert cleanly into native-playable direct MP4 URLs as backup
    final allPlayable = parsed.orderedPlayableStreams(
      qualityOrder: const ['480p', '720p'],
    );
    expect(allPlayable.length, 3);
    expect(
      allPlayable.last.playableUrl,
      'https://pixeldrain.com/api/file/test123?download',
    );
    expect(parsed.mirror1080p, isEmpty);
  });

  test('LocalVideoProxy serves multi-chunk 206 ranges including moov-at-end MP4s', () async {
    final payload = Uint8List.fromList(
      List<int>.generate(900 * 1024, (i) => i % 251),
    );
    // Write realistic ftyp (32B) + free (8B) + mdat header so moovAtStart is false
    payload.setAll(0, [0, 0, 0, 32, 0x66, 0x74, 0x79, 0x70]); // ftyp
    payload.setAll(32, [0, 0, 0, 8, 0x66, 0x72, 0x65, 0x65]); // free
    payload.setAll(40, [0, 13, 0xbb, 0xa0, 0x6d, 0x64, 0x61, 0x74]); // mdat
    final mockUpstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    mockUpstream.listen((req) async {
      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      int start = 0;
      int end = payload.length - 1;
      if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
        final parts = rangeHeader.substring(6).split('-');
        start = int.parse(parts[0]);
        if (parts.length > 1 && parts[1].isNotEmpty) {
          end = int.parse(parts[1]);
        }
        req.response.statusCode = HttpStatus.partialContent;
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/${payload.length}',
        );
      } else {
        req.response.statusCode = HttpStatus.ok;
      }
      final slice = payload.sublist(start, end + 1);
      req.response.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/octet-stream',
      );
      req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      req.response.headers.set(HttpHeaders.contentLengthHeader, slice.length);
      req.response.add(slice);
      await req.response.close();
    });

    try {
      final upstreamUrl =
          'http://127.0.0.1:${mockUpstream.port}/ro/mock-video.mp4';
      final proxied = await LocalVideoProxy.instance.prepareStreamUrl(upstreamUrl);
      expect(proxied, isNotNull);

      final client = HttpClient();
      final tailStart = payload.length - 4096;
      final req = await client.getUrl(proxied!);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=$tailStart-${payload.length - 1}');
      final res = await req.close();
      expect(res.statusCode, HttpStatus.partialContent);
      expect(res.headers.contentType?.mimeType, 'video/mp4');
      expect(
        res.headers.value(HttpHeaders.contentRangeHeader),
        'bytes $tailStart-${payload.length - 1}/${payload.length}',
      );

      final received = BytesBuilder();
      await for (final chunk in res) {
        received.add(chunk);
      }
      final actual = received.takeBytes();
      expect(actual.length, 4096);
      expect(actual, equals(payload.sublist(tailStart)));
      client.close(force: true);
    } finally {
      LocalVideoProxy.instance.releaseAllSessions();
      await mockUpstream.close(force: true);
    }
  });

  test('AnimeService integrates with live YLnime-API endpoints', () async {
    final ongoing = await service.fetchOngoingAnime(1);
    expect(ongoing, isNotEmpty);
    expect(ongoing.first.endpoint, isNotEmpty);

    final completed = await service.fetchCompletedAnimePage(1);
    expect(completed.items, isNotEmpty);
    expect(completed.hasNext, isTrue);

    final schedule = await service.fetchSchedule();
    expect(schedule, isNotEmpty);
    expect(schedule.first.updatedDay, isNotEmpty);

    final genres = await service.fetchGenres();
    expect(genres, isNotEmpty);
    expect(genres.first.endpoint, isNotEmpty);

    final byGenre = await service.fetchAnimeByGenrePage('action', page: 1);
    expect(byGenre.items, isNotEmpty);

    final search = await service.fetchAnimeList(letter: 'A');
    expect(search.length, greaterThan(40));

    final searchRes = await service.searchAnime('naruto');
    expect(searchRes, isNotEmpty);

    final opmDetail = await service.fetchAnimeDetail('opm-sub-indo/');
    expect(opmDetail.title, 'One Punch Man');
    expect(opmDetail.episodes, isNotEmpty);

    final onePiece = await service.fetchAnimeDetail('1piece-sub-indo');
    expect(onePiece.title, 'One Piece');
    expect(onePiece.detail.any((d) => d.startsWith('Status:')), isTrue);
    expect(onePiece.sinopsis, isNotEmpty);

    final epDirect = await service.fetchEpisodeDetail(
      'al-150441-1179',
      animeEndpoint: '1piece-sub-indo',
    );
    expect(epDirect.title, 'One Piece Episode 1179');
    expect(epDirect.mirror720p, isNotEmpty);
    expect(epDirect.watchUrl, contains('ylnime.com'));
    expect(epDirect.hasDirectStream, isTrue);
    expect(epDirect.orderedDirectStreams(), isNotEmpty);
    expect(epDirect.prevEpisodeId, 'al-150441-1178');
    expect(epDirect.nextEpisodeId, 'al-150441-1180');

    // Verifikasi fallback pencarian slug via animeTitle saat animeEndpoint kosong
    final epFallback = await service.fetchEpisodeDetail(
      'al-150441-1179',
      animeTitle: 'One Piece',
    );
    expect(epFallback.seriesSlug, '1piece-sub-indo');
    expect(epFallback.mirror720p, isNotEmpty);
  });

  test('CastRelayService serves token-protected watch HTML, 206 Range proxy, and two-way remote sync', () async {
    final payload = Uint8List.fromList(
      List<int>.generate(4096, (i) => (i * 7) % 251),
    );
    String? seenUserAgent;
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    upstream.listen((req) async {
      seenUserAgent = req.headers.value(HttpHeaders.userAgentHeader);
      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      int start = 0;
      int end = payload.length - 1;
      if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
        final parts = rangeHeader.substring(6).split('-');
        start = int.parse(parts[0]);
        if (parts.length > 1 && parts[1].isNotEmpty) {
          end = int.parse(parts[1]);
        }
        req.response.statusCode = HttpStatus.partialContent;
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/${payload.length}',
        );
      } else {
        req.response.statusCode = HttpStatus.ok;
      }
      final slice = payload.sublist(start, end + 1);
      req.response.headers.set(HttpHeaders.contentTypeHeader, 'video/mp4');
      req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      req.response.headers.set(HttpHeaders.contentLengthHeader, slice.length);
      req.response.add(slice);
      await req.response.close();
    });

    final client = HttpClient();
    try {
      final started = await CastRelayService.instance.startWebShare(
        CastMediaPayload(
          episodeId: 'ep-cast-1',
          episodeTitle: 'Episode <1>',
          animeTitle: 'Anime "Test"',
          thumbUrl: '',
          streamUrl: 'http://127.0.0.1:${upstream.port}/cast-test.mp4',
          streamType: 'mp4',
          quality: '720p',
          initialPositionSec: 45,
        ),
        hostOverride: '127.0.0.1',
      );
      expect(started, isTrue);

      final shareUrl = CastRelayService.instance.state.shareUrl!;
      final watchUri = Uri.parse(shareUrl);
      final token = watchUri.pathSegments.last;

      // 1. Valid watch HTML renders safely escaped title & stream player
      final watchReq = await client.getUrl(watchUri);
      final watchRes = await watchReq.close();
      expect(watchRes.statusCode, HttpStatus.ok);
      final watchHtml = await watchRes.transform(utf8.decoder).join();
      expect(watchHtml, contains('Episode &lt;1&gt;'));
      expect(watchHtml, contains('/stream/$token/video.mp4'));

      // 2. Wrong token is rejected cleanly with 404
      final badReq = await client.getUrl(
        watchUri.replace(path: '/watch/invalidtoken'),
      );
      final badRes = await badReq.close();
      await badRes.drain<void>();
      expect(badRes.statusCode, HttpStatus.notFound);

      // 3. Proxied MP4 Range request preserves User-Agent and exact bytes
      final streamReq = await client.getUrl(
        watchUri.replace(path: '/stream/$token/video.mp4'),
      );
      streamReq.headers.set(HttpHeaders.rangeHeader, 'bytes=128-255');
      final streamRes = await streamReq.close();
      expect(streamRes.statusCode, HttpStatus.partialContent);
      final streamBytes = await streamRes.fold<List<int>>(
        <int>[],
        (prev, chunk) => prev..addAll(chunk),
      );
      expect(streamBytes, equals(payload.sublist(128, 256)));
      expect(seenUserAgent, contains('Mozilla/5.0'));

      // 4. Two-way remote command sync updates phone & browser cleanly
      await CastRelayService.instance.remoteSeekTo(120);
      final syncReq = await client.getUrl(
        watchUri.replace(
          path: '/api/$token/sync',
          queryParameters: {'cid': 'tv1', 'pos': '120', 'dur': '1400', 'paused': '0'},
        ),
      );
      final syncRes = await syncReq.close();
      expect(syncRes.statusCode, HttpStatus.ok);
      final syncJson = jsonDecode(
        await syncRes.transform(utf8.decoder).join(),
      ) as Map<String, dynamic>;
      expect(syncJson['cmd'], 'seek');
      expect(syncJson['seekSec'], 120);
      expect(CastRelayService.instance.state.viewerCount, 1);
      expect(CastRelayService.instance.state.remoteDurationSec, 1400);
    } finally {
      client.close(force: true);
      await CastRelayService.instance.disconnectAll();
      await upstream.close(force: true);
    }
  });
}
