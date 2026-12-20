import 'package:video_player/video_player.dart';

VideoPlayerController createFileVideoControllerImpl(
  Uri fileUri, {
  VideoPlayerOptions? videoPlayerOptions,
  VideoViewType viewType = VideoViewType.textureView,
}) {
  return VideoPlayerController.networkUrl(
    fileUri,
    videoPlayerOptions: videoPlayerOptions,
    viewType: viewType,
  );
}
