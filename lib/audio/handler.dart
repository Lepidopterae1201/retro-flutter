import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

/// Playback that survives the screen being off, with system controls.
class Handler extends BaseAudioHandler with SeekHandler {
  final player = AudioPlayer();

  Handler() {
    player.playbackEventStream.listen((_) => _publish());
    player.playingStream.listen((_) => _publish());
  }

  Future<void> playFile(String path, String title) async {
    final duration = await player.setFilePath(path);
    mediaItem.add(MediaItem(id: path, title: title, duration: duration));
    await player.play();
  }

  void _publish() {
    playbackState.add(
      PlaybackState(
        controls: [
          player.playing ? MediaControl.pause : MediaControl.play,
          MediaControl.stop,
        ],
        systemActions: const {MediaAction.seek},
        processingState: switch (player.processingState) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: player.playing,
        updatePosition: player.position,
      ),
    );
  }

  @override
  Future<void> play() => player.play();

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> stop() async {
    await player.stop();
    await super.stop();
  }
}
