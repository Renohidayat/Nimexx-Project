import 'dart:io';
import 'package:video_player/video_player.dart';

VideoPlayerController createFileVideoControllerImpl(
  Uri fileUri, {
  VideoPlayerOptions? videoPlayerOptions,
  VideoViewType viewType = VideoViewType.textureView,
}) {
  return VideoPlayerController.file(
    File.fromUri(fileUri),
    videoPlayerOptions: videoPlayerOptions,
    viewType: viewType,
  );
}
