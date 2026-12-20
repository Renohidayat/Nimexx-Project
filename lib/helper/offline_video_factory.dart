import 'package:video_player/video_player.dart';

import 'offline_video_factory_stub.dart'
    if (dart.library.io) 'offline_video_factory_io.dart' as impl;

/// Creates a [VideoPlayerController] backed by a local file URI on IO platforms.
VideoPlayerController createFileVideoController(
  Uri fileUri, {
  VideoPlayerOptions? videoPlayerOptions,
  VideoViewType viewType = VideoViewType.textureView,
}) =>
    impl.createFileVideoControllerImpl(
      fileUri,
      videoPlayerOptions: videoPlayerOptions,
      viewType: viewType,
    );
