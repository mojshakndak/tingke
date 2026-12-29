class NeteaseEndpoints {
  NeteaseEndpoints._();

  static const String host = 'https://music.163.com';
  static const String qrKey = '$host/api/login/qrcode/unikey';
  static const String qrCheck = '$host/api/login/qrcode/client/login';
  static const String qrLoginPage = '$host/login';
  static const String account = '$host/api/nuser/account/get';
  static const String search = '$host/api/cloudsearch/pc';
  static const String songUrlV1 = '$host/api/song/enhance/player/url/v1';
  static const String songUrl = '$host/api/song/enhance/player/url';
  static const String lyric = '$host/api/song/lyric';
  static const String userPlaylist = '$host/api/user/playlist';
  static const String playlistDetail = '$host/api/v6/playlist/detail';
  static const String likeGet = '$host/api/song/like/get';
  static const String songDetail = '$host/api/song/detail';
  static const String like = '$host/api/song/like';
  static const String playlistTracks = '$host/api/playlist/tracks';
  static const String playlistCreate = '$host/api/playlist/create';
  static const String playlistRename = '$host/api/playlist/update/name';
  static const String playlistRemove = '$host/api/playlist/remove';
  static const String playlistSubscribe = '$host/api/playlist/subscribe';
  static const String recommendSongs = '$host/api/v3/discovery/recommend/songs';
  static const String toplist = '$host/api/toplist';
  static const String artistDetail = '$host/api/v1/artist';
  static const String artistTopSongs = '$host/api/artist/top/song';
  static const String artistAlbums = '$host/api/artist/albums';
  static const String albumDetail = '$host/api/v1/album';
  static const String newSongs = '$host/api/v1/discovery/new/songs';
}
