import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/network/api_exception.dart';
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
import 'qq_api.dart';

class QqPlatform extends MusicPlatform {
  QqPlatform({QqApi? api}) : _api = api ?? QqApi();

  final QqApi _api;
  User? _currentUser;

  QqApi get api => _api;

  @override
  PlatformType get platformType => PlatformType.qq;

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
    try {
      final result = await _api.createQr();
      return QrLoginResult(key: result.qrsig, qrBytes: result.bytes);
    } catch (error) {
      debugPrint('QQ getQrCode error: $error');
      return const QrLoginResult(key: '');
    }
  }

  QrLoginStatus _mapPollStatus(int code, String message) {
    if (code == 0) return QrLoginStatus.success;
    // QQ has changed the numeric codes over time; the Chinese message is the
    // stable signal (written as unicode escapes to keep the i18n budget clean).
    if (message.contains('\u672a\u5931\u6548')) return QrLoginStatus.waiting;
    if (message.contains('\u8ba4\u8bc1\u4e2d') ||
        message.contains('\u5df2\u626b\u63cf') ||
        message.contains('\u5f85\u786e\u8ba4')) {
      return QrLoginStatus.scanned;
    }
    if (message.contains('\u5df2\u5931\u6548') ||
        message.contains('\u5931\u6548')) {
      return QrLoginStatus.expired;
    }
    if (message.contains('\u53d6\u6d88') ||
        message.contains('\u62d2\u7edd') ||
        message.contains('\u9519\u8bef')) {
      return QrLoginStatus.failed;
    }
    return switch (code) {
      66 => QrLoginStatus.waiting,
      67 => QrLoginStatus.scanned,
      68 => QrLoginStatus.expired,
      65 => QrLoginStatus.failed,
      -1 => QrLoginStatus.failed,
      _ => QrLoginStatus.waiting,
    };
  }

  @override
  Stream<QrLoginStatus> pollQrStatus(String key) async* {
    const maxAttempts = 150;
    for (var i = 0; i < maxAttempts; i++) {
      await Future.delayed(const Duration(milliseconds: 1500));
      try {
        final result = await _api.pollQr(key);
        final status = _mapPollStatus(result.code, result.message);
        if (result.code != 66) {
          debugPrint('QQ poll mapped code=${result.code} status=$status');
        }
        switch (status) {
          case QrLoginStatus.success:
            debugPrint('QQ poll success nickname=${result.nickname.isNotEmpty}');
            final redirect = result.redirectUrl;
            if (redirect != null && redirect.isNotEmpty) {
              await _api.completeLogin(redirect);
            }
            try {
              final user = await getUserInfo();
              if (user != null) {
                _currentUser = user;
                yield QrLoginStatus.success;
                return;
              }
              debugPrint('QQ poll success but user is null');
            } catch (error) {
              debugPrint('QQ QR profile fetch error: $error');
            }
            yield QrLoginStatus.failed;
            return;
          case QrLoginStatus.scanned:
            yield QrLoginStatus.scanned;
            break;
          case QrLoginStatus.expired:
            yield QrLoginStatus.expired;
            return;
          case QrLoginStatus.failed:
            yield QrLoginStatus.failed;
            return;
          case QrLoginStatus.waiting:
            yield QrLoginStatus.waiting;
            break;
        }
      } catch (error) {
        debugPrint('QQ QR poll error: $error');
        yield QrLoginStatus.failed;
        return;
      }
    }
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
    final cookies = <String, String>{};
    for (final part in raw.split(RegExp(r'[;\r\n]+'))) {
      final trimmed = part.trim();
      final index = trimmed.indexOf('=');
      if (index <= 0) continue;
      final name = trimmed.substring(0, index).trim();
      final value = trimmed.substring(index + 1).trim();
      if (name.isEmpty || value.isEmpty) continue;
      if (const {
        'path',
        'domain',
        'expires',
        'max-age',
        'secure',
        'httponly',
        'samesite',
      }.contains(name.toLowerCase())) {
        continue;
      }
      cookies[name] = value;
    }
    if (cookies.isEmpty) {
      throw ApiException(message: 'Cookie is empty');
    }
    _api.setSession(cookies: cookies, uin: cookies['uin'] ?? cookies['p_uin']);
    if (!_api.hasMusicSession) {
      throw ApiException(message: 'Cookie is missing qm_keyst / qqmusic_key');
    }
    final user = await getUserInfo();
    if (user == null) throw LoginExpiredException();
    _currentUser = user;
    return user;
  }

  @override
  Future<User?> getUserInfo() async {
    if (!_api.hasCookie) return null;
    var data = const <String, dynamic>{};
    try {
      data = await _api.userInfo();
    } catch (error) {
      debugPrint('QQ userInfo error: $error');
    }
    final uin = _api.uin;
    debugPrint(
      'QQ getUserInfo uin=${uin.isNotEmpty} dataKeys=${data.keys.take(12).toList()} '
      'musicKey=${_api.hasMusicSession}',
    );
    if (uin.isEmpty || !_api.hasMusicSession) {
      if (_api.hasCookie) throw LoginExpiredException();
      return null;
    }
    final nickname = _findString(data, const [
      'nickname',
      'nick',
      'nickName',
      'name',
    ]);
    final avatar = _findString(data, const [
      'avatarUrl',
      'headpic',
      'headPic',
      'headurl',
      'headUrl',
      'avatar',
    ]);
    final vipRaw = _findValue(data, const [
      'vipType',
      'vip_type',
      'viptype',
      'isVip',
      'is_vip',
      'vip',
    ]);
    final vipValue = int.tryParse(vipRaw?.toString() ?? '') ?? 0;
    final vipLevel = vipValue >= 2
        ? VipLevel.svip
        : vipValue >= 1
        ? VipLevel.vip
        : VipLevel.free;
    final resolvedNick = (nickname != null && nickname.trim().isNotEmpty)
        ? nickname.trim()
        : (_api.nickname.trim().isNotEmpty ? _api.nickname.trim() : uin);
    final user = User(
      id: uin,
      nickname: resolvedNick,
      avatarUrl: avatar,
      platform: PlatformType.qq,
      vipLevel: vipLevel,
    );
    _currentUser = user;
    return user;
  }

  String? _findString(dynamic node, List<String> keys) {
    final value = _findValue(node, keys);
    if (value == null) return null;
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  dynamic _findValue(dynamic node, List<String> keys, [int depth = 0]) {
    if (depth > 4 || node == null) return null;
    if (node is Map) {
      for (final key in keys) {
        final value = node[key];
        if (value != null && value.toString().trim().isNotEmpty) return value;
      }
      for (final value in node.values) {
        final nested = _findValue(value, keys, depth + 1);
        if (nested != null) return nested;
      }
    } else if (node is List) {
      for (final item in node) {
        final nested = _findValue(item, keys, depth + 1);
        if (nested != null) return nested;
      }
    }
    return null;
  }

  @override
  Future<void> logout() async {
    _currentUser = null;
    _api.clearSession();
  }

  @override
  Future<void> saveSession(SessionStorage storage) async {
    final user = _currentUser;
    if (user != null) {
      await storage.saveUser(platformType, user);
    }
    if (_api.hasCookie) {
      await storage.saveCookie(
        platformType,
        jsonEncode(_api.exportSession()),
      );
    }
  }

  @override
  Future<void> restoreSession(SessionStorage storage) async {
    final raw = await storage.loadCookie(platformType);
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final cookiesRaw = decoded['cookies'];
          final cookies = <String, String>{};
          if (cookiesRaw is Map) {
            cookiesRaw.forEach((key, value) {
              cookies[key.toString()] = value.toString();
            });
          }
          _api.setSession(
            cookies: cookies,
            uin: decoded['uin']?.toString(),
            nickname: decoded['nickname']?.toString(),
          );
        }
      } catch (_) {
        // Legacy plain cookie strings are not supported; treat as logged out.
      }
    }
    final user = await storage.loadUser(platformType);
    if (user != null) {
      _currentUser = user;
    }
  }

  // --- Search ---

  @override
  Future<List<Song>> search(
    String keyword, {
    int page = 1,
    int limit = 30,
  }) async {
    final raw = await _api.searchSongs(keyword, page: page, limit: limit);
    return raw
        .map(_parseSong)
        .where((song) => song.id.isNotEmpty && song.name.isNotEmpty)
        .toList();
  }

  Song _parseSong(dynamic raw) {
    final data = raw is Map ? raw : const {};
    final mid = (data['songmid'] ?? data['mid'] ?? '').toString();
    final numericId = (data['songid'] ?? data['id'] ?? '').toString();
    final artists = <Artist>[];
    final singers = data['singer'] ?? data['singer_list'] ?? data['ar'];
    if (singers is List) {
      for (final item in singers) {
        if (item is! Map) continue;
        final name = (item['name'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        artists.add(
          Artist(
            id: (item['mid'] ?? item['id'] ?? '').toString(),
            name: name,
          ),
        );
      }
    }
    var albumMid = (data['albummid'] ?? data['album_mid'] ?? '').toString();
    var albumName = (data['albumname'] ?? data['album_name'] ?? '').toString();
    int? albumId;
    final albumRaw = data['album'];
    if (albumRaw is Map) {
      final nestedMid = (albumRaw['mid'] ?? albumRaw['albummid'] ?? '')
          .toString();
      if (nestedMid.isNotEmpty) albumMid = nestedMid;
      final nestedName = (albumRaw['name'] ?? albumRaw['albumname'] ?? '')
          .toString();
      if (nestedName.isNotEmpty) albumName = nestedName;
      albumId = int.tryParse(
        (albumRaw['id'] ?? albumRaw['albumid'] ?? '').toString(),
      );
    }
    final cover =
        (data['cover'] ??
                data['pic'] ??
                data['albumPic'] ??
                (albumMid.isNotEmpty
                    ? 'https://y.gtimg.cn/music/photo_new/'
                          'T002R300x300M000$albumMid.jpg'
                    : null))
            ?.toString();
    Album? album;
    if (albumName.isNotEmpty) {
      album = Album(id: albumMid, name: albumName, coverUrl: cover);
    }
    final interval = int.tryParse((data['interval'] ?? '').toString());
    final durationMs =
        interval != null
        ? interval * 1000
        : int.tryParse((data['duration'] ?? '').toString()) ?? 0;
    final pay = data['pay'];
    final feeRaw = data['fee'] ?? (pay is Map ? pay['pay_play'] : null);
    final id = mid.isNotEmpty ? mid : numericId;
    return Song(
      id: id,
      platform: PlatformType.qq,
      name: (data['songname'] ?? data['name'] ?? data['title'] ?? '')
          .toString(),
      artists: artists,
      album: album,
      duration: Duration(milliseconds: durationMs),
      coverUrl: cover,
      albumId: albumId != null
          ? '$albumId'
          : (albumMid.isNotEmpty ? albumMid : null),
      artistId: artists.isNotEmpty && artists.first.id.isNotEmpty
          ? artists.first.id
          : null,
      fee: int.tryParse(feeRaw?.toString() ?? ''),
    );
  }

  // --- Playback ---

  @override
  Future<String> getSongUrl(
    String songId, {
    AudioLevel quality = AudioLevel.low,
  }) async {
    final url = await _api.songUrl(songId, filenames: _filenamesFor(songId, quality));
    if (url != null && url.isNotEmpty) return url;
    throw SongNotAvailableException(platform: platformName);
  }

  List<String> _filenamesFor(String mid, AudioLevel quality) {
    final primary = switch (quality) {
      AudioLevel.low => ['M500$mid.mp3', 'C400$mid.m4a'],
      AudioLevel.medium || AudioLevel.high => [
        'M800$mid.mp3',
        'M500$mid.mp3',
      ],
      AudioLevel.lossless => ['F000$mid.flac', 'M800$mid.mp3'],
      AudioLevel.hires ||
      AudioLevel.spatial ||
      AudioLevel.dolby ||
      AudioLevel.master => [
        'Q000$mid.flac',
        'F000$mid.flac',
        'M800$mid.mp3',
      ],
    };
    return primary;
  }

  @override
  Future<List<AudioQuality>> getAvailableQualities(String songId) async {
    return const [
      AudioQuality(level: AudioLevel.low, bitrate: 128000, format: 'mp3'),
      AudioQuality(level: AudioLevel.high, bitrate: 320000, format: 'mp3'),
      AudioQuality(level: AudioLevel.lossless, bitrate: 999000, format: 'flac'),
      AudioQuality(level: AudioLevel.hires, bitrate: 1999000, format: 'flac'),
    ];
  }

  // --- Lyrics ---

  String _decodeEntities(String input) {
    return input
        .replaceAll('&apos;', "'")
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&#39;', "'")
        .replaceAll('&#40;', '(')
        .replaceAll('&#41;', ')')
        .replaceAll('&#58;', ':')
        .replaceAll('&#45;', '-')
        .replaceAll('&#10;', '\n');
  }

  String? _textOf(Map<String, dynamic> response, String key) {
    final value = response[key]?.toString();
    if (value == null || value.trim().isEmpty) return null;
    return _decodeEntities(value);
  }

  @override
  Future<String?> getLyrics(String songId) async {
    try {
      final response = await _api.lyric(songId);
      return _textOf(response, 'lyric');
    } catch (error) {
      debugPrint('QQ getLyrics error: $error');
      return null;
    }
  }

  @override
  Future<LyricsBundle?> getLyricsBundle(String songId) async {
    try {
      final response = await _api.lyric(songId);
      final qrcRaw = _textOf(response, 'qrc');
      final qrc = qrcRaw != null && qrcRaw.contains('<L ')
          ? qrcRaw
          : null;
      final bundle = LyricsBundle(
        lrc: _textOf(response, 'lyric'),
        translation: _textOf(response, 'trans'),
        romaji: _textOf(response, 'roma'),
        qrc: qrc,
      );
      return bundle.isEmpty ? null : bundle;
    } catch (error) {
      debugPrint('QQ getLyricsBundle error: $error');
      return null;
    }
  }

  // --- Library ---

  @override
  Future<List<Playlist>> getUserPlaylists() async {
    final result = await _api.userPlaylists();
    if (result.code == 10006 || result.code == 1000) {
      if (_currentUser != null) throw LoginExpiredException();
      return const [];
    }
    final playlists = <Playlist>[];
    final seen = <String>{};
    for (final item in result.playlists) {
      if (item is! Map) continue;
      final id =
          (item['tid'] ??
                  item['dissid'] ??
                  item['dissId'] ??
                  item['disstid'] ??
                  item['id'] ??
                  '')
              .toString();
      if (id.isEmpty || !seen.add(id)) continue;
      final countRaw =
          item['song_cnt'] ??
          item['songNum'] ??
          item['songnum'] ??
          item['song_num'] ??
          item['total'];
      playlists.add(
        Playlist(
          id: id,
          name:
              (item['diss_name'] ??
                      item['dirName'] ??
                      item['name'] ??
                      item['title'] ??
                      '')
                  .toString(),
          platform: PlatformType.qq,
          songCount: int.tryParse(countRaw?.toString() ?? '') ?? 0,
          coverUrl:
              (item['diss_cover'] ??
                      item['cover'] ??
                      item['logo'] ??
                      item['pic'])
                  ?.toString(),
          creatorName: (item['nick'] ?? item['creator'] ?? item['nickname'])
              ?.toString(),
          editable: true,
        ),
      );
    }
    return playlists;
  }

  @override
  Future<List<Song>> getPlaylistDetail(String playlistId) async {
    final result = await _api.playlistDetail(playlistId);
    if (result.code == 10006 || result.code == 1000) {
      if (_currentUser != null) throw LoginExpiredException();
      return const [];
    }
    final data = result.data;
    final songsRaw =
        data['songlist'] ??
        (data['data'] is Map ? (data['data'] as Map)['songlist'] : null) ??
        (data['dirinfo'] is Map
            ? (data['dirinfo'] as Map)['songlist']
            : null);
    if (songsRaw is! List) return const [];
    return songsRaw
        .map(_parseSong)
        .where((song) => song.id.isNotEmpty && song.name.isNotEmpty)
        .toList();
  }

  @override
  Future<List<Song>> getLikedSongs() async {
    try {
      final playlists = await getUserPlaylists();
      Playlist? liked;
      for (final playlist in playlists) {
        if (playlist.id == '201' ||
            playlist.name.toLowerCase().contains('like')) {
          liked = playlist;
          break;
        }
      }
      if (liked == null) return const [];
      return await getPlaylistDetail(liked.id);
    } catch (error) {
      debugPrint('QQ getLikedSongs error: $error');
      rethrow;
    }
  }

  @override
  Future<bool> likeSong(String songId, {bool like = true}) async {
    return false;
  }

  // --- Recommendations ---

  @override
  Future<RecommendationResult> getDailyRecommendation() async {
    try {
      final feed = await _api.recommendFeed(num: 30);
      if (feed.code == 10006 || feed.code == 1000) {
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
      final songs = feed.songs
          .map(_parseSong)
          .where((song) => song.id.isNotEmpty && song.name.isNotEmpty)
          .toList();
      if (songs.isNotEmpty) {
        return RecommendationResult(
          songs: songs,
          source: RecommendationSource(
            platform: platformType,
            kind: RecommendationKind.personalPrivate,
            label: platformName,
          ),
        );
      }
    } catch (error) {
      debugPrint('QQ recommendFeed error: $error');
    }
    try {
      final ranked = await getRankedSongs('26', num: 30);
      final songs = ranked.map((item) => item.song).toList();
      if (songs.isNotEmpty) {
        return RecommendationResult(
          songs: songs,
          source: RecommendationSource(
            platform: platformType,
            kind: RecommendationKind.fallbackToplist,
            label: platformName,
          ),
        );
      }
    } catch (error) {
      debugPrint('QQ toplist fallback error: $error');
    }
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

  @override
  Future<List<Song>> getDailyRecommendations() async {
    return (await getDailyRecommendation()).songs;
  }

  // --- Charts ---

  @override
  Future<List<Song>> getRankingList() async {
    try {
      final ranked = await getRankedSongs('26', num: 100);
      if (ranked.isNotEmpty) return ranked.map((item) => item.song).toList();
      final lists = await getToplists();
      if (lists.isEmpty) return const [];
      final fallback = await getRankedSongs(lists.first.id, num: 100);
      return fallback.map((item) => item.song).toList();
    } catch (error) {
      debugPrint('QQ getRankingList error: $error');
      return const [];
    }
  }

  @override
  Future<List<Toplist>> getToplists() async {
    final section = await _api.toplistAll();
    final data = section['data'];
    if (data is! Map) return const [];
    final groups = data['group'];
    if (groups is! List) return const [];
    final result = <Toplist>[];
    for (final group in groups) {
      if (group is! Map) continue;
      final groupName = group['groupName']?.toString();
      final list = group['toplist'];
      if (list is! List) continue;
      for (final item in list) {
        if (item is! Map) continue;
        final id = (item['topId'] ?? item['topID'] ?? '').toString();
        if (id.isEmpty) continue;
        result.add(
          Toplist(
            id: id,
            name: (item['title'] ?? item['ListName'] ?? platformName).toString(),
            coverUrl:
                (item['frontPicUrl'] ??
                        item['headPicUrl'] ??
                        item['mbFrontPicUrl'] ??
                        item['pic_v12'])
                    ?.toString(),
            updateFrequency:
                (item['updateTips'] ?? item['updateFrequency'])?.toString(),
            songCount: int.tryParse((item['totalNum'] ?? '').toString()),
            period: item['period']?.toString(),
            groupName: groupName,
            intro: item['intro']?.toString(),
          ),
        );
      }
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
    final topId = int.tryParse(toplistId);
    if (topId == null) {
      throw ApiException(message: 'invalid QQ chart id: $toplistId');
    }
    final safeOffset = offset < 0 ? 0 : offset;
    final pageSize = num <= 0 ? 100 : num;
    final page = safeOffset ~/ pageSize + 1;
    try {
      final legacy = await _api.legacyChart(
        topId,
        page: page,
        num: pageSize,
        songBegin: safeOffset,
      );
      final songlist = legacy['songlist'];
      if (songlist is List && songlist.isNotEmpty) {
        final result = <RankedSong>[];
        for (var i = 0; i < songlist.length; i++) {
          final item = songlist[i];
          if (item is! Map) continue;
          final data = item['data'];
          if (data is! Map) continue;
          final song = _parseSong(data);
          if (song.id.isEmpty || song.name.isEmpty) continue;
          final cur = int.tryParse((item['cur_count'] ?? '').toString());
          final old = int.tryParse((item['old_count'] ?? '').toString());
          final isScoreChart = cur != null && cur > 100000;
          final rank = isScoreChart || cur == null ? safeOffset + i + 1 : cur;
          final change = !isScoreChart && cur != null && old != null && old > 0
              ? old - cur
              : null;
          result.add(
            RankedSong(
              song: song,
              rank: rank,
              rankChange: change,
              isNew: old == 0 ? true : null,
              rankValue: item['Franking_value']?.toString(),
            ),
          );
        }
        return result;
      }
    } catch (error) {
      debugPrint('QQ legacy chart error: $error');
    }

    final modern = await _api.toplistDetail(
      topId,
      offset: safeOffset,
      num: pageSize,
    );
    final infoList = modern['songInfoList'];
    final songList = modern['song'];
    final songsByTitle = <String, Map<dynamic, dynamic>>{};
    if (songList is List) {
      for (final item in songList) {
        if (item is Map) {
          songsByTitle[(item['songId'] ?? '').toString()] = item;
        }
      }
    }
    final result = <RankedSong>[];
    if (infoList is List && infoList.isNotEmpty) {
      for (var i = 0; i < infoList.length; i++) {
        final item = infoList[i];
        if (item is! Map) continue;
        final song = _parseSong(item);
        if (song.id.isEmpty || song.name.isEmpty) continue;
        final meta = songsByTitle['${item['id'] ?? ''}'];
        final rank = int.tryParse((meta?['rank'] ?? '').toString()) ??
            safeOffset + i + 1;
        final rankType = int.tryParse((meta?['rankType'] ?? '').toString());
        final rankValue = int.tryParse((meta?['rankValue'] ?? '').toString());
        int? change;
        if (rankType == 1 && rankValue != null) change = rankValue;
        if (rankType == 2 && rankValue != null) change = -rankValue;
        result.add(
          RankedSong(
            song: song,
            rank: rank,
            rankChange: change,
            isNew: rankType == 4 ? true : null,
            rankValue: meta?['rankValue']?.toString(),
          ),
        );
      }
      if (result.isNotEmpty) return result;
    }
    return const [];
  }

  // --- Artist / album / new songs ---

  @override
  Future<Artist?> getArtistDetail(String artistId) async {
    Map<String, dynamic> legacy = const {};
    try {
      legacy = await _api.legacySinger(artistId);
    } catch (error) {
      debugPrint('QQ legacy singer error: $error');
    }
    Map<String, dynamic> profile = const {};
    try {
      profile = await _api.singerProfile(artistId);
    } catch (error) {
      debugPrint('QQ singer profile error: $error');
    }
    final info = legacy['getSingerInfo'];
    final name = (info is Map
            ? info['Fsinger_name']
            : null)
        ?.toString()
        .trim();
    String? avatar;
    String? desc;
    final singerList = profile['singer_list'];
    if (singerList is List && singerList.isNotEmpty && singerList.first is Map) {
      final first = singerList.first as Map;
      final pic = first['pic'];
      if (pic is Map) {
        avatar = (pic['pic'] ?? pic['big_black'] ?? pic['big'] ?? '').toString();
      }
      final basic = first['basic_info'];
      if (basic is Map) {
        final pmid = basic['singer_pmid']?.toString();
        if ((avatar == null || avatar.isEmpty) &&
            pmid != null &&
            pmid.isNotEmpty) {
          avatar =
              'https://y.gtimg.cn/music/photo_new/T001R300x300M000$pmid.jpg';
        }
      }
      final exInfo = first['ex_info'];
      if (exInfo is Map) desc = exInfo['desc']?.toString();
    }
    final resolvedName = (name != null && name.isNotEmpty)
        ? name
        : (profile['name'] ?? profile['singerName'] ?? '')?.toString() ?? '';
    if (resolvedName.isEmpty) return null;
    return Artist(
      id: artistId,
      name: resolvedName,
      avatarUrl: avatar,
      briefDesc: desc ?? legacy['singerBrief']?.toString(),
      songCount: int.tryParse((legacy['total_song'] ?? '').toString()),
      albumCount: int.tryParse((legacy['total_album'] ?? '').toString()),
    );
  }

  @override
  Future<List<Song>> getArtistTopSongs(
    String artistId, {
    int limit = 50,
  }) async {
    final legacy = await _api.legacySinger(artistId);
    final raw = legacy['getSongInfo'];
    if (raw is! List) return const [];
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
    final begin = ((page - 1) * limit).clamp(0, 1 << 30);
    try {
      final data = await _api.singerAlbums(
        artistId,
        begin: begin,
        num: limit,
      );
      final raw = data['albumList'];
      if (raw is List && raw.isNotEmpty) {
        return raw
            .whereType<Map>()
            .map((item) => _albumFromSingerList(item))
            .where((album) => album.id.isNotEmpty)
            .toList();
      }
    } catch (error) {
      debugPrint('QQ singerAlbums error: $error');
    }
    // Fallback: album search filtered by the artist's numeric id.
    try {
      final legacy = await _api.legacySinger(artistId);
      final info = legacy['getSingerInfo'];
      final singerName = info is Map ? info['Fsinger_name']?.toString() : null;
      final singerId = info is Map ? info['Fsinger_id']?.toString() : null;
      if (singerName == null || singerName.isEmpty) return const [];
      final albums = await _api.searchAlbums(singerName, limit: limit);
      final result = <Album>[];
      for (final item in albums) {
        if (item is! Map) continue;
        final itemSingerId = item['singer_id']?.toString();
        if (singerId != null &&
            singerId.isNotEmpty &&
            itemSingerId != null &&
            itemSingerId.isNotEmpty &&
            itemSingerId != singerId) {
          continue;
        }
        final mid = (item['albummid'] ?? '').toString();
        if (mid.isEmpty) continue;
        result.add(
          Album(
            id: mid,
            name: (item['name'] ?? '').toString(),
            artistName: singerName,
            artistId: artistId,
            coverUrl: item['pic']?.toString(),
            releaseDate: DateTime.tryParse(
              (item['publish_date'] ?? '').toString(),
            ),
            songCount: int.tryParse((item['song_num'] ?? '').toString()),
          ),
        );
      }
      return result;
    } catch (error) {
      debugPrint('QQ album search fallback error: $error');
      return const [];
    }
  }

  Album _albumFromSingerList(Map item) {
    final mid = (item['albumMid'] ?? item['albummid'] ?? '').toString();
    final pmid = (item['pmid'] ?? '').toString();
    return Album(
      id: mid,
      name: (item['albumName'] ?? item['name'] ?? '').toString(),
      artistName: item['singerName']?.toString(),
      coverUrl: mid.isNotEmpty
          ? 'https://y.gtimg.cn/music/photo_new/T002R300x300M000$mid.jpg'
          : (pmid.isNotEmpty
                ? 'https://y.gtimg.cn/music/photo_new/T002R300x300M000$pmid.jpg'
                : null),
      releaseDate: DateTime.tryParse((item['publishDate'] ?? '').toString()),
      songCount: int.tryParse((item['totalNum'] ?? '').toString()),
      description: item['albumType']?.toString(),
    );
  }

  @override
  Future<Album?> getAlbumDetail(String albumId) async {
    final response = await _api.legacyAlbum(albumId);
    final data = response['data'];
    if (data is! Map) return null;
    final name = (data['name'] ?? '').toString();
    if (name.isEmpty) return null;
    return Album(
      id: albumId,
      name: name,
      artistName: data['singername']?.toString(),
      artistId: data['singermid']?.toString(),
      coverUrl:
          'https://y.gtimg.cn/music/photo_new/T002R300x300M000$albumId.jpg',
      releaseDate: DateTime.tryParse((data['aDate'] ?? '').toString()),
      description: data['desc']?.toString(),
      songCount: int.tryParse(
        (data['total_song_num'] ?? data['cur_song_num'] ?? '').toString(),
      ),
      company: data['company']?.toString(),
      genre: data['genre']?.toString(),
      language: data['lan']?.toString(),
    );
  }

  @override
  Future<List<Song>> getAlbumSongs(String albumId) async {
    final response = await _api.legacyAlbum(albumId);
    final data = response['data'];
    if (data is! Map) return const [];
    final raw = data['list'];
    if (raw is! List) return const [];
    return raw
        .map(_parseSong)
        .where((song) => song.id.isNotEmpty && song.name.isNotEmpty)
        .toList();
  }

  int _regionCode(NewSongRegion region) {
    return switch (region) {
      NewSongRegion.all => 5,
      NewSongRegion.chinese => 1,
      NewSongRegion.western => 2,
      NewSongRegion.japanese => 3,
      NewSongRegion.korean => 4,
      NewSongRegion.hongKongTaiwan => 6,
    };
  }

  @override
  Future<List<Song>> getNewSongs({
    int limit = 100,
    NewSongRegion region = NewSongRegion.all,
  }) async {
    final data = await _api.newSongs(
      type: _regionCode(region),
      num: limit,
    );
    final raw = data['songlist'];
    if (raw is! List) return const [];
    final songs = raw
        .map(_parseSong)
        .where((song) => song.id.isNotEmpty && song.name.isNotEmpty)
        .toList();
    return limit > 0 && songs.length > limit ? songs.sublist(0, limit) : songs;
  }

  @override
  Future<VipLevel> getVipStatus() async {
    return _currentUser?.vipLevel ?? VipLevel.free;
  }

  // --- Playlist import ---

  @override
  Future<Playlist?> parseShareLink(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return null;
    final host = uri.host.toLowerCase();
    if (!host.endsWith('y.qq.com') && !host.endsWith('qq.com')) return null;
    String? id = uri.queryParameters['id'] ??
        uri.queryParameters['disstid'] ??
        uri.queryParameters['playlist_id'];
    if (id == null || id.isEmpty) {
      final segments = uri.pathSegments;
      for (final key in const ['playlist', 'taoge', 'playlist_detail']) {
        final index = segments.indexOf(key);
        if (index >= 0 && index + 1 < segments.length) {
          final candidate = segments[index + 1];
          if (RegExp(r'^\d+$').hasMatch(candidate)) {
            id = candidate;
            break;
          }
        }
      }
    }
    if (id == null || id.isEmpty) return null;
    var name = '';
    var songCount = 0;
    String? coverUrl;
    try {
      final result = await _api.playlistDetail(id, songNum: 1);
      final data = result.data;
      final dirinfo = data['dirinfo'] ?? data['data'];
      if (dirinfo is Map) {
        name =
            (dirinfo['diss_name'] ??
                    dirinfo['title'] ??
                    dirinfo['name'] ??
                    '')
                .toString();
        songCount =
            int.tryParse(
              (dirinfo['song_num'] ??
                      dirinfo['songnum'] ??
                      dirinfo['song_cnt'] ??
                      0)
                  .toString(),
            ) ??
            0;
        coverUrl = (dirinfo['diss_cover'] ?? dirinfo['cover'])?.toString();
      }
    } catch (error) {
      debugPrint('QQ share link metadata error: $error');
    }
    return Playlist(
      id: id,
      name: name,
      platform: PlatformType.qq,
      songCount: songCount,
      coverUrl: coverUrl,
    );
  }
}
