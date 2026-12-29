import 'package:tingke/models/audio_quality.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/playlist.dart';
import 'package:tingke/models/song.dart';
import 'package:tingke/models/user.dart';
import 'package:tingke/platform/base/music_platform.dart';

/// 测试用平台实现。不支持的抽象成员保持显式失败。
///
/// 抽象成员无法省略，所以下面那些 `throw UnimplementedError()` 是**测试专用**
/// 的：任何走到它们的调用都说明被测代码碰了不该碰的东西。
class FakeMusicPlatform extends MusicPlatform {
  FakeMusicPlatform({
    this.type = PlatformType.netease,
    this.platformNameOverride = 'FakePlatform',
    this.loggedIn = true,
  });

  final PlatformType type;
  final String platformNameOverride;
  final bool loggedIn;

  /// 非空 ⇒ getUserPlaylists 返回它（null 仍然抛 UnimplementedError：默认
  /// "这个假平台不提供歌单"，避免测试意外依赖一个假实现）。
  List<Playlist>? userPlaylists;

  @override
  PlatformType get platformType => type;

  @override
  String get platformName => platformNameOverride;

  @override
  bool get isLoggedIn => loggedIn;

  // ---------------------------------------------------------------------------
  // 下面全是"测试里不该被调用"的抽象成员。
  // ---------------------------------------------------------------------------

  @override
  Future<QrLoginResult> getQrCode() => throw UnimplementedError();

  @override
  Stream<QrLoginStatus> pollQrStatus(String key) => throw UnimplementedError();

  @override
  Future<LoginResult> loginByPhone(String phone, String code) =>
      throw UnimplementedError();

  @override
  Future<User?> getUserInfo() async => null;

  @override
  Future<void> logout() async {}

  @override
  Future<List<Song>> search(String keyword, {int page = 1, int limit = 30}) =>
      throw UnimplementedError();

  @override
  Future<String> getSongUrl(
    String songId, {
    AudioLevel quality = AudioLevel.low,
  }) => throw UnimplementedError();

  @override
  Future<List<AudioQuality>> getAvailableQualities(String songId) =>
      throw UnimplementedError();

  @override
  Future<String?> getLyrics(String songId) async => null;

  @override
  Future<List<Playlist>> getUserPlaylists() async {
    final playlists = userPlaylists;
    if (playlists == null) throw UnimplementedError();
    return playlists;
  }

  @override
  Future<List<Song>> getPlaylistDetail(String playlistId) =>
      throw UnimplementedError();

  @override
  Future<List<Song>> getLikedSongs() => throw UnimplementedError();

  @override
  Future<bool> likeSong(String songId, {bool like = true}) =>
      throw UnimplementedError();

  @override
  Future<List<Song>> getDailyRecommendations() => throw UnimplementedError();

  @override
  Future<List<Song>> getRankingList() => throw UnimplementedError();

  @override
  Future<VipLevel> getVipStatus() async => VipLevel.free;

  @override
  Future<Playlist?> parseShareLink(String url) async => null;
}
