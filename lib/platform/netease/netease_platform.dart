import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/network/api_exception.dart';
import '../../core/network/platform_http.dart';
import '../../core/storage/session_storage.dart';
import '../../lyrics/models/lyrics_bundle.dart';
import '../../models/album.dart';
import '../../models/artist.dart';
import '../../models/audio_quality.dart';
import '../../models/platform_type.dart';
import '../../models/playlist.dart';
import '../../models/recommendation_source.dart';
import '../../models/song.dart';
import '../../models/toplist.dart';
import '../../models/user.dart';
import '../base/music_platform.dart';
import 'netease_api.dart';

class NeteasePlatform extends MusicPlatform {
  NeteasePlatform({NeteaseApi? api}) : _api = api ?? NeteaseApi();

  final NeteaseApi _api;
  User? _currentUser;
  User? _freshLoginUser;
  String? _uid;

  NeteaseApi get api => _api;

  @override
  PlatformType get platformType => PlatformType.netease;

  @override
  String get platformName => platformType.displayName;

  @override
  bool get isLoggedIn => _currentUser != null;

  @override
  bool get supportsDailyRecommendations => true;

  @override
  bool get supportsPhoneLogin => false;

  @override
  bool get supportsArtistPage => true;

  @override
  bool get supportsAlbumPage => true;

  @override
  bool get supportsNewSongs => true;

  // --- Auth ---

  @override
  Future<QrLoginResult> getQrCode() async {
    _freshLoginUser = null;
    try {
      final key = await _api.qrUnikey();
      debugPrint('Netease getQrCode keyLen=${key.length}');
      return QrLoginResult(
        key: key,
        qrUrl: 'https://music.163.com/login?codekey=$key',
      );
    } catch (error) {
      debugPrint('Netease getQrCode error: $error');
      return const QrLoginResult(key: '');
    }
  }

  @override
  Stream<QrLoginStatus> pollQrStatus(String key) async* {
    const maxAttempts = 150;
    var lastCode = -1;
    for (var i = 0; i < maxAttempts; i++) {
      await Future.delayed(const Duration(seconds: 2));
      try {
        final result = await _api.qrCheck(key);
        if (result.code != lastCode) {
          lastCode = result.code;
          debugPrint(
            'Netease poll code=${result.code} '
            'cookie=${result.cookie != null} msg=${result.message}',
          );
        }
        if (result.code == 803) {
          debugPrint(
            'Netease QR 803 cookie=${result.cookie != null} '
            'hasCookie=${_api.hasCookie}',
          );
        }
        switch (result.code) {
          case 803:
            final cookie = result.cookie;
            if (cookie != null && cookie.isNotEmpty) {
              _api.setCookie(cookie);
            }
            try {
              final user = await getUserInfo();
              if (user != null) {
                _currentUser = user;
                _freshLoginUser = user;
                yield QrLoginStatus.success;
                return;
              }
              debugPrint('Netease QR 803 but profile is null');
            } catch (error) {
              debugPrint('Netease QR profile fetch error: $error');
            }
            yield QrLoginStatus.failed;
            return;
          case 802:
            yield QrLoginStatus.scanned;
            break;
          case 800:
            yield QrLoginStatus.expired;
            return;
          case 801:
            yield QrLoginStatus.waiting;
            break;
          default:
            debugPrint(
              'Netease QR unsupported code=${result.code} msg=${result.message}',
            );
            yield QrLoginStatus.failed;
            return;
        }
      } catch (error) {
        debugPrint('Netease QR poll error: $error');
        yield QrLoginStatus.failed;
        return;
      }
    }
    debugPrint('Netease QR poll timeout lastCode=$lastCode');
    yield QrLoginStatus.failed;
  }

  @override
  Future<LoginResult> sendPhoneCode(String phone) async {
    return const LoginResult(success: false, error: 'QR code login only');
  }

  @override
  Future<LoginResult> loginByPhone(String phone, String code) async {
    return const LoginResult(success: false, error: 'QR code login only');
  }

  @override
  Future<User?> loginWithCookie(String cookie) async {
    var raw = cookie.trim();
    if (raw.toLowerCase().startsWith('cookie:')) {
      raw = raw.substring(7).trim();
    }
    raw = raw.replaceAll(RegExp(r'[\r\n]+'), '; ').trim();
    if (raw.isEmpty || !raw.contains('MUSIC_U=')) {
      throw ApiException(message: 'Cookie is missing MUSIC_U');
    }
    _api.setCookie(raw);
    _freshLoginUser = null;
    final user = await getUserInfo();
    if (user == null) throw LoginExpiredException();
    _currentUser = user;
    return user;
  }

  @override
  Future<User?> getUserInfo() async {
    final fresh = _freshLoginUser;
    if (fresh != null) {
      _freshLoginUser = null;
      return fresh;
    }
    if (!_api.hasCookie) return null;
    final response = await _api.account();
    final profile = response['profile'];
    if (profile is! Map) {
      if (_api.hasCookie) throw LoginExpiredException();
      return null;
    }
    final account = response['account'];
    final id =
        (profile['userId'] ?? (account is Map ? account['id'] : null) ?? '')
            .toString();
    final nickname = (profile['nickname'] ?? '').toString();
    final vipType =
        int.tryParse(
          (profile['vipType'] ??
                  (account is Map ? account['vipType'] : null) ??
                  0)
              .toString(),
        ) ??
        0;
    final vipLevel = vipType >= 21
        ? VipLevel.svip
        : vipType >= 11
        ? VipLevel.vip
        : VipLevel.free;
    final user = User(
      id: id,
      nickname: nickname.isEmpty ? platformName : nickname,
      avatarUrl: profile['avatarUrl']?.toString(),
      platform: PlatformType.netease,
      vipLevel: vipLevel,
    );
    _currentUser = user;
    if (id.isNotEmpty) _uid = id;
    return user;
  }

  @override
  Future<void> logout() async {
    _currentUser = null;
    _freshLoginUser = null;
    _uid = null;
    _api.clearSession();
  }

  @override
  Future<void> saveSession(SessionStorage storage) async {
    final user = _currentUser;
    if (user != null) {
      await storage.saveUser(platformType, user);
    }
    final cookie = _api.cookie;
    if (cookie != null && cookie.isNotEmpty) {
      await storage.saveCookie(platformType, jsonEncode({'cookie': cookie}));
    }
  }

  @override
  Future<void> restoreSession(SessionStorage storage) async {
    final cookie = await storage.loadCookie(platformType);
    if (cookie != null && cookie.isNotEmpty) {
      if (cookie.trimLeft().startsWith('{')) {
        try {
          final decoded = jsonDecode(cookie);
          if (decoded is Map) {
            _api.setCookie(decoded['cookie']?.toString());
          }
        } catch (_) {
          _api.setCookie(cookie);
        }
      } else {
        _api.setCookie(cookie);
      }
    }
    final user = await storage.loadUser(platformType);
    if (user != null) {
      _currentUser = user;
      if (user.id.isNotEmpty) _uid = user.id;
    }
  }

  // --- Search ---

  @override
  Future<List<Song>> search(
    String keyword, {
    int page = 1,
    int limit = 30,
  }) async {
    final offset = (page - 1) * limit;
    final raw = await _api.searchSongs(keyword, limit: limit, offset: offset);
    return raw
        .map(_parseSong)
        .where((song) => song.id.isNotEmpty && song.name.isNotEmpty)
        .toList();
  }

  @override
  Future<List<Playlist>> searchPlaylists(
    String keyword, {
    int page = 1,
    int limit = 30,
  }) async {
    try {
      final offset = (page - 1) * limit;
      final raw = await _api.searchPlaylists(
        keyword,
        limit: limit,
        offset: offset,
      );
      return raw
          .map((item) => _parsePlaylist(item, editable: false))
          .where((playlist) => playlist.id.isNotEmpty)
          .toList();
    } catch (error) {
      debugPrint('Netease searchPlaylists error: $error');
      return const [];
    }
  }

  Song _parseSong(dynamic raw) {
    final data = raw is Map ? raw : const {};
    final artists = <Artist>[];
    final artistsRaw = data['ar'] ?? data['artists'];
    if (artistsRaw is List) {
      for (final item in artistsRaw) {
        if (item is! Map) continue;
        final name = (item['name'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        artists.add(Artist(id: (item['id'] ?? '').toString(), name: name));
      }
    }
    final albumRaw = data['al'] ?? data['album'];
    Album? album;
    String? cover;
    if (albumRaw is Map) {
      cover =
          albumRaw['picUrl']?.toString() ?? albumRaw['coverUrl']?.toString();
      final name = (albumRaw['name'] ?? '').toString();
      if (name.isNotEmpty) {
        album = Album(
          id: (albumRaw['id'] ?? '').toString(),
          name: name,
          coverUrl: cover,
        );
      }
    }
    cover ??= data['picUrl']?.toString();
    final durationMs =
        int.tryParse((data['dt'] ?? data['duration'] ?? 0).toString()) ?? 0;
    final albumId = album?.id;
    return Song(
      id: (data['id'] ?? '').toString(),
      platform: PlatformType.netease,
      name: (data['name'] ?? data['title'] ?? '').toString(),
      artists: artists,
      album: album,
      duration: Duration(milliseconds: durationMs),
      coverUrl: cover,
      albumId: albumId != null && albumId.isNotEmpty ? albumId : null,
      artistId: artists.isNotEmpty && artists.first.id.isNotEmpty
          ? artists.first.id
          : null,
      fee: int.tryParse((data['fee'] ?? '').toString()),
    );
  }

  Playlist _parsePlaylist(dynamic raw, {required bool editable}) {
    final data = raw is Map ? raw : const {};
    final creator = data['creator'];
    return Playlist(
      id: (data['id'] ?? '').toString(),
      name: (data['name'] ?? '').toString(),
      platform: PlatformType.netease,
      songCount:
          int.tryParse(
            (data['trackCount'] ?? data['songCount'] ?? 0).toString(),
          ) ??
          0,
      coverUrl:
          (data['coverImgUrl'] ?? data['coverUrl'] ?? data['picUrl'])
              ?.toString(),
      creatorName: (creator is Map
              ? creator['nickname']
              : data['creatorName'])
          ?.toString(),
      editable: editable,
      collected: data['subscribed'] == true,
    );
  }

  // --- Playback ---

  @override
  Future<String> getSongUrl(
    String songId, {
    AudioLevel quality = AudioLevel.low,
  }) async {
    for (final level in _levelsFor(quality)) {
      try {
        final url = await _api.songUrl(
          songId,
          level: level,
          bitrate: _bitrateFor(quality),
        );
        if (url != null && url.isNotEmpty) return url;
      } catch (error) {
        debugPrint('Netease songUrl level $level error: $error');
      }
    }
    throw SongNotAvailableException(platform: platformName);
  }

  List<String> _levelsFor(AudioLevel quality) {
    final requested = switch (quality) {
      AudioLevel.low => 'standard',
      AudioLevel.medium => 'higher',
      AudioLevel.high => 'exhigh',
      AudioLevel.lossless => 'lossless',
      AudioLevel.hires => 'hires',
      AudioLevel.spatial => 'jyeffect',
      AudioLevel.dolby => 'sky',
      AudioLevel.master => 'jymaster',
    };
    const fallback = ['exhigh', 'higher', 'standard'];
    return <String>{
      requested,
      ...fallback,
    }.toList(growable: false);
  }

  int _bitrateFor(AudioLevel quality) {
    return switch (quality) {
      AudioLevel.low => 128000,
      AudioLevel.medium => 192000,
      AudioLevel.high => 320000,
      AudioLevel.lossless => 999000,
      AudioLevel.hires => 1999000,
      AudioLevel.spatial => 999000,
      AudioLevel.dolby => 999000,
      AudioLevel.master => 1999000,
    };
  }

  @override
  Future<List<AudioQuality>> getAvailableQualities(String songId) async {
    return const [
      AudioQuality(level: AudioLevel.low, bitrate: 128000, format: 'mp3'),
      AudioQuality(level: AudioLevel.medium, bitrate: 192000, format: 'mp3'),
      AudioQuality(level: AudioLevel.high, bitrate: 320000, format: 'mp3'),
      AudioQuality(level: AudioLevel.lossless, bitrate: 999000, format: 'flac'),
      AudioQuality(level: AudioLevel.hires, bitrate: 1999000, format: 'flac'),
    ];
  }

  // --- Lyrics ---

  String? _lyricText(Map<String, dynamic> response, String key) {
    final section = response[key];
    if (section is! Map) return null;
    final text = section['lyric']?.toString();
    if (text == null || text.trim().isEmpty) return null;
    return text;
  }

  @override
  Future<String?> getLyrics(String songId) async {
    try {
      final response = await _api.lyrics(songId);
      return _lyricText(response, 'lrc');
    } catch (error) {
      debugPrint('Netease getLyrics error: $error');
      return null;
    }
  }

  @override
  Future<LyricsBundle?> getLyricsBundle(String songId) async {
    try {
      final response = await _api.lyrics(songId);
      final bundle = LyricsBundle(
        lrc: _lyricText(response, 'lrc'),
        translation: _lyricText(response, 'tlyric'),
        yrc: _lyricText(response, 'yrc'),
        yrcTranslation: _lyricText(response, 'ytlrc'),
        romaji:
            _lyricText(response, 'romalrc') ??
            _lyricText(response, 'yromalrc'),
      );
      return bundle.isEmpty ? null : bundle;
    } catch (error) {
      debugPrint('Netease getLyricsBundle error: $error');
      return null;
    }
  }

  // --- Library ---

  @override
  Future<List<Playlist>> getUserPlaylists() async {
    final uid = _uid ?? _currentUser?.id;
    if (uid == null || uid.isEmpty) return const [];
    try {
      final raw = await _api.userPlaylists(uid);
      final result = <Playlist>[];
      final seen = <String>{};
      for (final item in raw) {
        if (item is! Map) continue;
        final id = (item['id'] ?? '').toString();
        if (id.isEmpty || !seen.add(id)) continue;
        final creator = item['creator'];
        final creatorId = creator is Map ? creator['userId']?.toString() : null;
        result.add(
          Playlist(
            id: id,
            name: (item['name'] ?? '').toString(),
            platform: PlatformType.netease,
            songCount:
                int.tryParse(
                  (item['trackCount'] ?? item['songCount'] ?? 0).toString(),
                ) ??
                0,
            coverUrl: item['coverImgUrl']?.toString(),
            creatorName: creator is Map
                ? creator['nickname']?.toString()
                : null,
            editable: creatorId == uid,
            collected: item['subscribed'] == true,
          ),
        );
      }
      return result;
    } catch (error) {
      debugPrint('Netease getUserPlaylists error: $error');
      rethrow;
    }
  }

  @override
  Future<List<Song>> getPlaylistDetail(String playlistId) async {
    try {
      final response = await _api.playlistDetail(playlistId);
      final playlist = response['playlist'];
      if (playlist is! Map) return const [];
      final tracks = playlist['tracks'];
      if (tracks is List && tracks.isNotEmpty) {
        return tracks
            .map(_parseSong)
            .where((song) => song.id.isNotEmpty && song.name.isNotEmpty)
            .toList();
      }
      final trackIds = playlist['trackIds'];
      if (trackIds is List && trackIds.isNotEmpty) {
        final ids = <String>[];
        for (final item in trackIds) {
          if (item is Map) {
            final id = item['id']?.toString();
            if (id != null && id.isNotEmpty) ids.add(id);
          }
        }
        final songs = <Song>[];
        for (var i = 0; i < ids.length; i += 100) {
          final end = (i + 100).clamp(0, ids.length);
          final raw = await _api.songDetail(ids.sublist(i, end));
          songs.addAll(
            raw
                .map(_parseSong)
                .where((song) => song.id.isNotEmpty && song.name.isNotEmpty),
          );
        }
        return songs;
      }
      return const [];
    } catch (error) {
      debugPrint('Netease getPlaylistDetail error: $error');
      rethrow;
    }
  }

  @override
  Future<List<Song>> getLikedSongs() async {
    final uid = _uid ?? _currentUser?.id;
    if (uid == null || uid.isEmpty) return const [];
    try {
      final rawIds = await _api.likeIds(uid);
      final ids = <String>[
        for (final item in rawIds)
          if (item != null && item.toString().isNotEmpty) item.toString(),
      ];
      final songs = <Song>[];
      for (var i = 0; i < ids.length; i += 100) {
        final end = (i + 100).clamp(0, ids.length);
        final raw = await _api.songDetail(ids.sublist(i, end));
        songs.addAll(
          raw
              .map(_parseSong)
              .where((song) => song.id.isNotEmpty && song.name.isNotEmpty),
        );
      }
      return songs;
    } catch (error) {
      debugPrint('Netease getLikedSongs error: $error');
      rethrow;
    }
  }

  @override
  Future<bool> likeSong(String songId, {bool like = true}) async {
    try {
      return await _api.like(songId, like: like);
    } catch (error) {
      debugPrint('Netease likeSong error: $error');
      return false;
    }
  }

  @override
  Future<bool> addSongToPlaylist(String playlistId, Song song) async {
    if (playlistId.isEmpty || song.id.isEmpty) return false;
    try {
      return await _api.addTrack(playlistId, song.id);
    } catch (error) {
      debugPrint('Netease addSongToPlaylist error: $error');
      return false;
    }
  }

  @override
  Future<bool> removeSongFromPlaylist(String playlistId, Song song) async {
    if (playlistId.isEmpty || song.id.isEmpty) return false;
    try {
      return await _api.removeTrack(playlistId, song.id);
    } catch (error) {
      debugPrint('Netease removeSongFromPlaylist error: $error');
      return false;
    }
  }

  @override
  Future<Playlist?> createPlaylist(String name) async {
    try {
      final response = await _api.createPlaylist(name);
      final playlist = response['playlist'];
      final id = (playlist is Map
              ? playlist['id']
              : response['id'] ?? response['playlistId'])
          ?.toString();
      if (id == null || id.isEmpty) return null;
      return Playlist(
        id: id,
        name: name,
        platform: PlatformType.netease,
        editable: true,
      );
    } catch (error) {
      debugPrint('Netease createPlaylist error: $error');
      return null;
    }
  }

  @override
  Future<bool> renamePlaylist(String playlistId, String newName) async {
    try {
      return await _api.renamePlaylist(playlistId, newName);
    } catch (error) {
      debugPrint('Netease renamePlaylist error: $error');
      return false;
    }
  }

  @override
  Future<bool> deletePlaylist(String playlistId) async {
    try {
      return await _api.deletePlaylist(playlistId);
    } catch (error) {
      debugPrint('Netease deletePlaylist error: $error');
      return false;
    }
  }

  @override
  Future<bool> collectPlaylist(
    String playlistId, {
    bool collect = true,
  }) async {
    try {
      return await _api.subscribePlaylist(playlistId, collect: collect);
    } catch (error) {
      debugPrint('Netease collectPlaylist error: $error');
      return false;
    }
  }

  // --- Recommendations ---

  @override
  Future<RecommendationResult> getDailyRecommendation() async {
    final source = RecommendationSource(
      platform: platformType,
      kind: RecommendationKind.personalizedDaily,
      label: platformName,
    );
    try {
      final raw = await _api.recommendSongs();
      final songs = raw
          .map(_parseSong)
          .where((song) => song.id.isNotEmpty && song.name.isNotEmpty)
          .toList();
      if (songs.isEmpty) {
        return RecommendationResult(
          songs: const [],
          source: RecommendationSource(
            platform: platformType,
            kind: RecommendationKind.unavailable,
            label: platformName,
          ),
          error: platformName,
        );
      }
      return RecommendationResult(songs: songs, source: source);
    } catch (error) {
      final exception = apiExceptionOf(error);
      return RecommendationResult(
        songs: const [],
        source: RecommendationSource(
          platform: platformType,
          kind: RecommendationKind.unavailable,
          label: platformName,
          note: exception.message,
        ),
        error: exception.message,
      );
    }
  }

  @override
  Future<List<Song>> getDailyRecommendations() async {
    return (await getDailyRecommendation()).songs;
  }

  // --- Rankings ---

  @override
  Future<List<Song>> getRankingList() async {
    try {
      final lists = await getToplists();
      if (lists.isEmpty) return const [];
      final ranked = await getRankedSongs(lists.first.id, num: 100);
      return ranked.map((item) => item.song).toList();
    } catch (error) {
      debugPrint('Netease getRankingList error: $error');
      return const [];
    }
  }

  @override
  Future<List<Toplist>> getToplists() async {
    final raw = await _api.toplists();
    final result = <Toplist>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final id = (item['id'] ?? '').toString();
      if (id.isEmpty) continue;
      result.add(
        Toplist(
          id: id,
          name: (item['name'] ?? platformName).toString(),
          coverUrl: item['coverImgUrl']?.toString(),
          updateFrequency: item['updateFrequency']?.toString(),
          songCount: int.tryParse((item['trackCount'] ?? '').toString()),
          intro: item['description']?.toString(),
        ),
      );
    }
    return result;
  }

  @override
  Future<List<RankedSong>> getRankedSongs(
    String toplistId, {
    int offset = 0,
    int num = 100,
    String? period,
  }) async {
    final songs = await getPlaylistDetail(toplistId);
    if (songs.isEmpty) return const [];
    final start = offset < 0 ? 0 : offset;
    final end = num <= 0 ? songs.length : (start + num).clamp(0, songs.length);
    if (start >= songs.length) return const [];
    return [
      for (var i = start; i < end; i++)
        RankedSong(song: songs[i], rank: i + 1),
    ];
  }

  // --- Artist / album / new songs ---

  @override
  Future<Artist?> getArtistDetail(String artistId) async {
    final response = await _api.artistDetail(artistId);
    final artist = response['artist'];
    if (artist is! Map) return null;
    final name = (artist['name'] ?? '').toString();
    if (name.isEmpty) return null;
    return Artist(
      id: (artist['id'] ?? artistId).toString(),
      name: name,
      avatarUrl:
          artist['picUrl']?.toString() ?? artist['img1v1Url']?.toString(),
      briefDesc: artist['briefDesc']?.toString(),
      songCount: int.tryParse((artist['musicSize'] ?? '').toString()),
      albumCount: int.tryParse((artist['albumSize'] ?? '').toString()),
    );
  }

  @override
  Future<List<Song>> getArtistTopSongs(
    String artistId, {
    int limit = 50,
  }) async {
    final raw = await _api.artistTopSongs(artistId);
    final songs = raw
        .map(_parseSong)
        .where((song) => song.id.isNotEmpty && song.name.isNotEmpty)
        .toList();
    return limit > 0 && songs.length > limit ? songs.sublist(0, limit) : songs;
  }

  @override
  Future<List<Album>> getArtistAlbums(
    String artistId, {
    int page = 1,
    int limit = 30,
  }) async {
    final offset = (page - 1) * limit;
    final raw = await _api.artistAlbums(
      artistId,
      limit: limit,
      offset: offset < 0 ? 0 : offset,
    );
    final albums = <Album>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final id = (item['id'] ?? '').toString();
      if (id.isEmpty) continue;
      final artist = item['artist'];
      albums.add(
        Album(
          id: id,
          name: (item['name'] ?? '').toString(),
          artistName: artist is Map ? artist['name']?.toString() : null,
          artistId: artist is Map ? artist['id']?.toString() : null,
          coverUrl: item['picUrl']?.toString(),
          releaseDate: _parseMillis(item['publishTime']),
          description: item['description']?.toString(),
          songCount: int.tryParse((item['size'] ?? '').toString()),
        ),
      );
    }
    return albums;
  }

  DateTime? _parseMillis(dynamic value) {
    final ms = int.tryParse(value?.toString() ?? '');
    if (ms == null || ms <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  @override
  Future<Album?> getAlbumDetail(String albumId) async {
    final response = await _api.albumDetail(albumId);
    final album = response['album'];
    if (album is! Map) return null;
    final name = (album['name'] ?? '').toString();
    if (name.isEmpty) return null;
    final artist = album['artist'];
    return Album(
      id: (album['id'] ?? albumId).toString(),
      name: name,
      artistName: artist is Map ? artist['name']?.toString() : null,
      artistId: artist is Map ? artist['id']?.toString() : null,
      coverUrl: album['picUrl']?.toString(),
      releaseDate: _parseMillis(album['publishTime']),
      description: album['description']?.toString(),
      songCount: int.tryParse((album['size'] ?? '').toString()),
      company: album['company']?.toString(),
    );
  }

  @override
  Future<List<Song>> getAlbumSongs(String albumId) async {
    final response = await _api.albumDetail(albumId);
    final songs = response['songs'];
    if (songs is! List) return const [];
    return songs
        .map(_parseSong)
        .where((song) => song.id.isNotEmpty && song.name.isNotEmpty)
        .toList();
  }

  int _areaIdFor(NewSongRegion region) {
    return switch (region) {
      NewSongRegion.all => 0,
      NewSongRegion.chinese => 7,
      NewSongRegion.western => 96,
      NewSongRegion.japanese => 8,
      NewSongRegion.korean => 16,
      NewSongRegion.hongKongTaiwan => 6,
    };
  }

  @override
  Future<List<Song>> getNewSongs({
    int limit = 100,
    NewSongRegion region = NewSongRegion.all,
  }) async {
    final raw = await _api.newSongs(
      areaId: _areaIdFor(region),
      limit: limit,
    );
    final songs = raw
        .map(_parseSong)
        .where((song) => song.id.isNotEmpty && song.name.isNotEmpty)
        .toList();
    return limit > 0 && songs.length > limit ? songs.sublist(0, limit) : songs;
  }

  // --- VIP ---

  @override
  Future<VipLevel> getVipStatus() async {
    return _currentUser?.vipLevel ?? VipLevel.free;
  }

  // --- Playlist import ---

  @override
  Future<Playlist?> parseShareLink(String url) async {
    var candidate = url.trim();
    if (candidate.isEmpty) return null;
    var uri = Uri.tryParse(candidate);
    if (uri == null) return null;
    if (uri.host.endsWith('163cn.tv')) {
      final resolved = await _api.resolveShortUrl(candidate);
      if (resolved == null) return null;
      candidate = resolved;
      uri = Uri.tryParse(candidate);
      if (uri == null) return null;
    }
    final host = uri.host.toLowerCase();
    if (host != 'music.163.com' && !host.endsWith('.music.163.com')) {
      return null;
    }
    String? id = uri.queryParameters['id'];
    if (id == null || id.isEmpty) {
      final fragment = uri.fragment;
      if (fragment.contains('?')) {
        final query = Uri.tryParse(
          'https://music.163.com/?${fragment.split('?').last}',
        );
        id = query?.queryParameters['id'];
      }
    }
    if (id == null || id.isEmpty) {
      final segments = uri.pathSegments;
      for (final key in const ['playlist', 'toplist', 'album']) {
        final index = segments.indexOf(key);
        if (index >= 0 && index + 1 < segments.length) {
          id = segments[index + 1];
          break;
        }
      }
    }
    if (id == null || id.isEmpty) return null;

    var name = '';
    var songCount = 0;
    String? coverUrl;
    try {
      final detail = await _api.playlistDetail(id, limit: 1);
      final playlist = detail['playlist'];
      if (playlist is Map) {
        name = (playlist['name'] ?? '').toString();
        songCount =
            int.tryParse(
              (playlist['trackCount'] ?? playlist['songCount'] ?? 0).toString(),
            ) ??
            0;
        coverUrl = playlist['coverImgUrl']?.toString();
      }
    } catch (error) {
      debugPrint('Netease share link metadata error: $error');
    }
    return Playlist(
      id: id,
      name: name,
      platform: PlatformType.netease,
      songCount: songCount,
      coverUrl: coverUrl,
    );
  }
}
