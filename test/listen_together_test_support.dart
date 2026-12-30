import 'package:flutter_test/flutter_test.dart';
import 'package:tingke/features/listen_together/application/playback_bridge.dart';
import 'package:tingke/features/player/presentation/providers/player_provider.dart';
import 'package:tingke/models/artist.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/song.dart';

Song testSong(String id, String name, {PlatformType platform = PlatformType.kugou}) {
  return Song(
    id: id,
    platform: platform,
    name: name,
    artists: const <Artist>[Artist(id: '', name: '歌手')],
    duration: const Duration(minutes: 3),
  );
}

/// 可编程的假播放器：记录被调用的动作，并维护一份 [PlayerState]。
class FakePlaybackActions implements PlaybackActions {
  FakePlaybackActions({PlayerState? initial})
    : state = initial ?? const PlayerState();

  PlayerState state;
  final List<String> calls = <String>[];
  bool roomPlaybackMode = false;

  void setState(PlayerState next) {
    state = next;
  }

  @override
  Future<PlayerState> readState() async => state;

  @override
  Future<void> playSong(Song song) async {
    calls.add('playSong:${song.id}');
    final list = <Song>[...state.playlist];
    var index = list.indexWhere(
      (item) => item.id == song.id && item.platform == song.platform,
    );
    if (index == -1) {
      list.add(song);
      index = list.length - 1;
    }
    state = state.copyWith(
      currentSong: song,
      playlist: list,
      currentIndex: index,
      isPlaying: true,
      position: Duration.zero,
      duration: song.duration,
    );
  }

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek:${position.inMilliseconds}');
    state = state.copyWith(position: position);
  }

  @override
  Future<void> play() async {
    calls.add('play');
    state = state.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    state = state.copyWith(isPlaying: false);
  }

  @override
  Future<void> skipToNext() async {
    calls.add('next');
    if (state.playlist.isEmpty) return;
    final index = (state.currentIndex + 1) % state.playlist.length;
    final song = state.playlist[index];
    state = state.copyWith(
      currentSong: song,
      currentIndex: index,
      isPlaying: true,
      position: Duration.zero,
    );
  }

  @override
  Future<void> setRoomPlaybackMode(bool enabled) async {
    roomPlaybackMode = enabled;
  }

  @override
  Future<void> skipToPrevious() async {
    calls.add('previous');
    if (state.playlist.isEmpty) return;
    final index =
        (state.currentIndex - 1 + state.playlist.length) %
        state.playlist.length;
    final song = state.playlist[index];
    state = state.copyWith(
      currentSong: song,
      currentIndex: index,
      isPlaying: true,
      position: Duration.zero,
    );
  }
}

Future<void> waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 6),
  String? reason,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('waitFor timeout${reason == null ? '' : ': $reason'}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
