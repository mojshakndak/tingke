abstract final class PlaylistImportStrings {
  static const kugouHelp =
      '粘贴酷狗分享链接（也可以粘贴完整分享文案），或粘贴 M3U8、Tingke JSON 或「歌名 - 歌手」文本。';
  static const kugouLinkExample = 'https://t1.kugou.com/…';
  static const save = '保存到我的歌单';
  static const saved = '已保存到我的歌单';
  static const saveFailed = '未能保存到我的歌单，请重试';
  static const emptySource = '链接已识别，但没有读到可导入的歌曲。请检查歌单是否可分享，或稍后重试。';
  static const parseFailed = '无法读取歌单，请确认内容或网络后重试';
  static const playlistName = '歌单名称';
  static const sourceNameUnavailable = '未能从酷狗读取原歌单名，请填写名称后保存。';
  static const nameRequired = '请输入歌单名称';
  static const confirmName = '保存';
  static String previewSongCount(int count) => '已读取 $count 首歌曲';
}
