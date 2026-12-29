/// Centralised copy for the personal Tingke shell.
///
/// Kept under `l10n/` so the inherited Tingke i18n ratchet treats these as
/// catalogue strings instead of new hard-coded literals scattered across pages.
class Tk {
  Tk._();

  static const appName = '听刻';
  static const appTagline = '听歌，也记录专注';

  static const navDiscover = '发现';
  static const navTimer = '计时器';
  static const navAccount = '账号';

  static const kugou = '酷狗音乐';
  static const connectTitle = '连接音乐平台';
  static const loginChoose = '登录音乐平台';
  static const loginKugou = '扫码登录酷狗';
  static const loginRequired = '请先登录任一音乐平台账号';
  static const sessionExpired = '登录已过期，请重新登录';
  static String sessionExpiredFor(String platform) => '$platform登录已过期，请重新登录';
  static String loginFor(String platform) => '扫码登录$platform';
  static String accountTitleFor(String platform) => '$platform账号';
  static const goLogin = '去登录';
  static const retry = '重试';
  static const cancel = '取消';
  static const close = '关闭';
  static const loading = '正在加载…';
  static const unknownError = '操作失败，请稍后重试';

  static const searchHint = '搜索歌曲、歌手';
  static const cookieLogin = '使用 Cookie 登录';
  static const webLogin = '网页扫码登录（自动获取）';
  static const webLoginFailed = '网页登录未获取到 Cookie，请重试';
  static const qrFailedHint = '扫码被平台风控拦截时，请使用下方网页登录';
  static const cookieLoginTitle = '粘贴网页 Cookie';
  static const cookieLoginHint =
      '先在浏览器登录对应平台网页版，再复制完整 Cookie 粘贴到这里（网易云需含 MUSIC_U，QQ 音乐需含 qm_keyst）';
  static const cookieLoginConfirm = '登录';
  static const cookieLoginFailed = 'Cookie 登录失败';
  static const searchAction = '搜索';
  static const searchClear = '清空搜索';
  static const searchEmpty = '没有找到歌曲，试试其他关键词';
  static const searchLoadMore = '加载更多';
  static const searchMoreFailed = '更多结果加载失败，可以重新搜索';
  static String searchResults(String query) => '「$query」的搜索结果';

  static const sceneTitle = '场景';
  static const sceneFocusKeywords = ['纯音乐', '钢琴曲', '轻音乐', '白噪音'];
  static const sceneCommuteKeywords = ['华语流行', '轻快', '旅行', '公路'];
  static const sceneWorkoutKeywords = ['运动', '跑步', '摇滚', '节奏'];
  static const sceneRainyKeywords = ['雨天', '治愈', '民谣', '安静'];
  static const sceneBedtimeKeywords = ['助眠', '晚安', '摇篮曲', '轻音乐'];
  static const sceneLoading = '正在为场景选歌…';
  static const sceneEmpty = '这个场景暂时没有搜到可播放的歌曲，换一个试试';
  static const sceneFailed = '场景选歌失败';
  static String sceneLoaded(String label, int count) =>
      '「$label」已载入 $count 首，正在随机播放';
  static String scenePlaying(String label, int count) =>
      '正在随机播放「$label」· $count 首';
  static String sceneQueueSummary(int shown, int total) =>
      shown >= total ? '本轮候选 $total 首' : '本轮候选 $total 首 · 展示前 $shown 首';

  static const timerTitle = '计时器';
  static const timerRunning = '计时中';
  static const modePomodoro = '番茄钟';
  static const modeStopwatch = '正计时';
  static const phaseFocus = '专注';
  static const phaseShortBreak = '短休息';
  static const phaseLongBreak = '长休息';
  static const timerPomodoroHint = '专注结束自动切换到休息，每完成 4 次进入长休息';
  static const timerStopwatchHint = '无限制正计时，时间会一直增加，由你决定何时结束';
  static const timerStart = '开始';
  static const timerPause = '暂停';
  static const timerResume = '继续';
  static const timerSwitchHint = '正在计时，结束当前计时后可切换模式';
  static const timerFinish = '结束并保存';
  static const timerSkipBreak = '跳过休息';
  static const todayFocus = '今日专注';
  static const totalFocus = '累计专注';
  static const focusTimes = '完成次数';
  static const recentRecords = '最近记录';
  static const noRecords = '还没有专注记录。开始一次番茄钟或正计时，结束后会出现在这里。';
  static const clearRecords = '清空记录';
  static const clearConfirmTitle = '清空计时记录？';
  static const clearConfirmBody =
      '清空后无法恢复最近记录，但不会影响今日专注、累计专注和完成次数。正在进行的计时也不受影响。';
  static const clearAction = '清空';
  static const sessionPomodoro = '番茄钟专注';
  static const sessionStopwatch = '正计时';
  static const sessionCompleted = '已完成';
  static const sessionEndedEarly = '提前结束';
  static const cycleProgress = '本轮进度';
  static String cycleHint(int done) => '已完成 $done / 4';
  static String minShort(int minutes) => '$minutes 分钟';
  static String hoursMinutes(int hours, int minutes) =>
      hours > 0 ? '$hours 小时 $minutes 分钟' : '$minutes 分钟';
  static String secondsShort(int seconds) => '$seconds 秒';
  static String recordCount(int count) => '$count 条';
  static const focusReadError = '计时记录读取失败，已从空白状态开始';
  static const focusSaveError = '计时记录保存失败，请检查手机存储';

  // 专注统计：累计卡片下方的日、周、月历史。
  static const focusStats = '专注统计';
  static const dayStats = '日统计';
  static const weekStats = '周统计';
  static const monthStats = '月统计';
  static const previousPeriod = '上一周期';
  static const nextPeriod = '下一周期';
  static const backToToday = '回到今天';
  static const viewSelectedDay = '查看当日';
  static const dayFocus = '当日专注';
  static const weekFocus = '本周专注';
  static const monthFocus = '本月专注';
  static const selectedWeekFocus = '当周专注';
  static const selectedMonthFocus = '当月专注';
  static const week = '周';
  static const month = '月';
  static const weekdayNames = ['一', '二', '三', '四', '五', '六', '日'];

  /// Full duration for totals and the selected-day detail.
  static String focusDuration(int seconds) {
    if (seconds <= 0) return hoursMinutes(0, 0);
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final rest = seconds % 60;
    if (hours > 0) return hoursMinutes(hours, minutes);
    if (minutes > 0) {
      return rest == 0 ? hoursMinutes(0, minutes) : '$minutes 分 $rest 秒';
    }
    return secondsShort(rest);
  }

  /// Short duration for a calendar cell, where only narrow columns fit.
  static String focusDurationCompact(int seconds) {
    if (seconds <= 0) return '—';
    if (seconds < 60) return '$seconds秒';
    final totalMinutes = seconds ~/ 60;
    if (totalMinutes < 60) return '$totalMinutes分';
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    return minutes == 0 ? '$hours小时' : '$hours时$minutes分';
  }

  static String fullDate(int year, int month, int day) => '$year年$month月$day日';
  static String yearMonth(int year, int month) => '$year年$month月';
  static String monthDay(int month, int day) => '$month月$day日';
  static String dateRange(
    int startYear,
    int startMonth,
    int startDay,
    int endYear,
    int endMonth,
    int endDay,
  ) {
    if (startYear == endYear) {
      if (startMonth == endMonth) {
        return '$startMonth月$startDay日 – $endDay日';
      }
      return '$startMonth月$startDay日 – $endMonth月$endDay日';
    }
    return '$startYear年$startMonth月$startDay日 – '
        '$endYear年$endMonth月$endDay日';
  }

  static String focusDaySemantics(int month, int day, int seconds) =>
      '$month月$day日，专注 ${focusDuration(seconds)}';

  static const accountTitle = '账号';
  static const kugouAccount = '酷狗账号';
  static const connecting = '正在恢复登录…';
  static const connected = '已连接';
  static const notConnected = '未登录';
  static const localMode = '本机模式';
  static const logout = '退出登录';
  static const logoutConfirmTitle = '退出酷狗账号？';
  static const logoutConfirmBody = '退出后仍可浏览本机收藏和歌单；查看酷狗歌单需要重新登录。';
  static String logoutConfirmTitleFor(String platform) => '退出$platform账号？';
  static String logoutConfirmBodyFor(String platform) =>
      '退出后仍可浏览本机收藏和歌单；查看$platform歌单需要重新登录。';
  static const logoutAction = '退出';
  static const localDataNote = '收藏与歌单数据保存在本机';

  static const tabFavorites = '收藏';
  static const tabPlaylists = '歌单';
  static const tabRanking = '听歌排行榜';
  static const favoritesEmptyTitle = '还没有收藏歌曲';
  static const favoritesEmptyBody = '点歌曲旁的爱心即可收藏到听刻。';
  static String favoritesCount(int count) => '听刻收藏 $count 首';
  static const favoriteRemoteFailed = '酷狗收藏写入失败，本机收藏未改变';
  static const favoriteMissingSongId = '这首歌缺少必要的歌曲信息，无法收藏';
  static const localFavoriteAdded = '已收藏到听刻';
  static const localFavoriteRemoved = '已取消听刻收藏';

  static const playlistsImport = '导入歌单';
  static const playlistsRefresh = '刷新歌单';
  static const myPlaylists = '我的歌单';
  static const addToPlaylist = '添加到歌单';
  static const noMyPlaylistsForAdding = '还没有本机歌单，可在「账号 → 歌单」先导入一个';
  static const kugouPlaylists = '酷狗歌单';
  static String platformPlaylists(String platform) => '$platform歌单';
  static const noMyPlaylists = '还没有本地歌单，点「导入歌单」粘贴分享链接、M3U8 或文本';
  static const noKugouPlaylists = '登录酷狗后，这里会显示你的酷狗歌单';
  static String noPlatformPlaylists(String platform) =>
      '登录$platform后，这里会显示你的$platform歌单';
  static const kugouPlaylistsEmpty = '酷狗账号里暂时没有读到歌单';
  static String platformPlaylistsEmpty(String platform) =>
      '$platform账号里暂时没有读到歌单';
  static const songsCount = '首';
  static String playlistSongCount(int count) => '$count 首';
  static const playlistLoading = '正在读取歌单…';
  static const playlistEmpty = '这个歌单没有可读取的歌曲';
  static const playlistLoadFailed = '读取歌单失败，请稍后重试';
  static const copyToLocal = '复制到我的歌单';
  static String copyName(String name) => '$name · 听刻副本';
  static String copiedToLocal(String name) => '已复制为本地歌单「$name」';
  static const copyFailed = '复制失败，请稍后重试';
  static const shufflePlay = '随机播放';
  static const playAll = '顺序播放';
  static const localPlaylistTag = '本地歌单';
  static const cloudPlaylistTag = '云端歌单';

  static const rankingTitle = '听歌排行榜';
  static const rankingHint = '按播放次数从高到低排列 · 最多展示前 100 首';
  static const rankingEmptyTitle = '排行榜还是空的';
  static const rankingEmptyBody = '播放歌曲后会自动累计次数，次数越多排名越靠前。';
  static String playCount(int count) => '$count 次';
  static String totalPlayCount(int count) => '累计播放 $count 次';
  static String rankingDistinct(int count) => '上榜 $count 首';
  static const unknownSong = '未知歌曲';
  static const unknownArtist = '未知歌手';
  static const topBadge = 'TOP 100';
  static const rankingRefresh = '刷新排行榜';
}
