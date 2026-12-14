import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimexx/service/cast_relay_service.dart';
import 'package:nimexx/theme/nimexx_theme.dart';
import 'package:nimexx/widgets/episode/cast_control_sheet.dart';

void main() {
  testWidgets(
    'CastControlSheet hides Android Miracast option and shows iOS AirPlay card on iOS',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildNimexxDarkTheme(),
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: ElevatedButton(
                    onPressed: () {
                      unawaited(
                        showCastControlSheet(
                          context,
                          autoDiscover: false,
                          media: const CastMediaPayload(
                            episodeId: 'ep-ios-1',
                            episodeTitle: 'Episode 1',
                            animeTitle: 'Solo Leveling',
                            thumbUrl: '',
                            streamUrl: 'https://example.com/video.mp4',
                            streamType: 'mp4',
                            quality: '720p',
                          ),
                        ),
                      );
                    },
                    child: const Text('Buka Cast'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Buka Cast'));
        await tester.pumpAndSettle();

        expect(
          find.text('Mirror Layar OS Android (Miracast / Smart View)'),
          findsNothing,
        );
        expect(find.text('AirPlay & Transmisi Layar iOS'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
}
