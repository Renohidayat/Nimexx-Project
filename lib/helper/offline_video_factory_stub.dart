import 'package:video_player/video_player.dart';

VideoPlayerController createFileVideoControllerImpl(
  Uri fileUri, {
  VideoPlayerOptions? videoPlayerOptions,
}) {
  return VideoPlayerController.networkUrl(
    fileUri,
    videoPlayerOptions: videoPlayerOptions,
  );
}
