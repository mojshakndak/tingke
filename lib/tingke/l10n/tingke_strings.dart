/// Centralised copy for the personal Tingke shell.
///
/// Kept under `l10n/` so the inherited Tingke i18n ratchet treats these as
/// catalogue strings instead of new hard-coded literals scattered across pages.
class Tk {
  Tk._();

  static const appName = '听刻';
  static const appTagline = '听歌，也记录专注';

  static const navDiscover = '发现';
  static const navTogether = '一起听';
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
  static const save = '保存';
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

  // 一起听
  static const togetherTitle = '一起听';
  static const togetherNearbyTitle = '附近的房间';
  static const togetherNearbySearching = '正在搜索同一 Wi-Fi 下的房间…';
  static const togetherNearbyUnnamed = '未命名房间';
  static const togetherIntro = '两台手机连接同一 Wi-Fi 或热点，输入房间码就能一起听歌、聊天';
  static const togetherNickname = '昵称';
  static const togetherNicknameHint = '对方看到的名字，不填会随机生成';
  static const togetherCreateRoom = '创建房间';
  static const togetherJoinTitle = '加入房间';
  static const togetherCodeLabel = '房间码';
  static const togetherCodeHint = '输入 4 位房间码';
  static const togetherJoin = '加入房间';
  static const togetherJoinHint = '需要对方已创建房间，且两台手机在同一 Wi-Fi 或热点下';
  static const togetherManualToggle = '找不到房间？手动输入房主地址';
  static const togetherManualLabel = '房主地址（IP:端口）';
  static const togetherManualHint = '例如 192.168.43.1:47812';
  static const togetherManualInvalid = '地址格式不正确，请输入 IP:端口';
  static const togetherLeave = '退出房间';
  static const togetherLeaveConfirmTitle = '退出一起听？';
  static const togetherLeaveConfirmBody = '本次一起听记录会保存到本机，之后可以在记录里查看。';
  static const togetherRoomCode = '房间码';
  static const togetherWaitingPeer = '等待对方输入房间码加入…';
  static const togetherPeerJoined = '对方已加入';
  static const togetherPeerLeft = '对方已离开，等待重新加入…';
  static const togetherSameNetworkHint = '让对方连接同一 Wi-Fi 或热点，然后输入上面的房间码';
  static const togetherManualAddress = '手动地址';
  static const togetherMembers = '房间成员';
  static const togetherHostBadge = '房主';
  static const togetherGuestBadge = '成员';
  static const togetherNowPlaying = '一起在听';
  static const togetherNothingPlaying = '还没有播放歌曲，去播放器点一首吧';
  static const togetherBothCanControl = '双方都可以在播放器切歌、快进或暂停';
  static const togetherSyncPending = '正在同步播放状态…';
  static const togetherChatTitle = '聊天';
  static const togetherChatEmpty = '发条消息打个招呼吧';
  static const togetherChatHint = '说点什么…';
  static const togetherSend = '发送';
  static const togetherHistoryTitle = '一起听记录';
  static const togetherHistoryEmpty = '还没有一起听记录';
  static const togetherHistoryChatCount = '条聊天';
  static const togetherHistorySongCount = '首歌';
  static const togetherHistoryEvents = '查看详情';
  static const togetherHistoryDetailTitle = '本次记录';
  static const togetherRoleHost = '我是房主';
  static const togetherRoleGuest = '我是成员';
  static const togetherWithPeer = '和';
  static const togetherGuestPrefix = '听众';

  // 设置（框架）
  static const settingsTitle = '设置';
  static const settingsBack = '返回';
  static const settingsPlaceholderTitle = '设置功能建设中';
  static const settingsPlaceholderBody = '这里会作为听刻的设置入口，后续再加入外观、播放、存储等具体选项。';
  static const settingsPlaybackOrderTitle = '第一顺位播放源';
  static const settingsPlaybackOrderHint = '播放失败时按此顺序自动切换到下一个音源';
  static const settingsSearchOrderTitle = '第一顺位搜索源';
  static const settingsSearchOrderHint = '搜索失败时按此顺序自动切换到下一个音源';
  static const settingsRecommendationOrderTitle = '第一顺位推荐源';
  static const settingsRecommendationOrderHint =
      '为你推荐时按此顺序优先选用音源，第一顺位不可用时自动顺延下一个';
  static const settingsFirstPriority = '第一顺位';
  static const settingsMoveUp = '上移';
  static const settingsMoveDown = '下移';
  static const settingsMoreComing = '更多设置将陆续加入';
  static const togetherNoPeer = '暂无对方昵称';
  static const togetherEventJoin = '加入房间';
  static const togetherEventLeave = '离开房间';
  static const togetherEventChat = '聊天';
  static const togetherEventPlaySong = '点歌';
  static const togetherEventNext = '下一首';
  static const togetherEventPrevious = '上一首';
  static const togetherEventSeek = '快进';
  static const togetherEventPlay = '继续播放';
  static const togetherEventPause = '暂停';
  static const togetherErrorNotFound = '没有找到房间，请确认对方已创建房间且在同一 Wi-Fi 或热点下';
  static const togetherErrorConnect = '连接房主失败，请确认在同一网络后重试';
  static const togetherErrorHostStart = '创建房间失败，请确认端口未被占用后重试';
  static const togetherErrorDisconnected = '与房主的连接已断开';
  static const togetherErrorRejectedFull = '房间已满';
  static const togetherErrorRejectedVersion = '双方应用版本不一致，请升级后再试';
  static const togetherErrorRejectedCode = '房间码不正确';
  static const togetherErrorGeneric = '操作失败，请稍后重试';
  static const togetherTransferWaiting = '本机无法播放，正在请求对方传歌…';
  static const togetherTransferSending = '正在把歌曲传给对方…';
  static const togetherTransferReceiving = '正在接收对方传来的歌曲…';
  static const togetherTransferFailed = '歌曲传输失败，可重新切歌后再试';
  static const togetherCacheTitle = '一起听缓存';
  static const togetherCacheEmpty = '没有一起听缓存';
  static const togetherCacheHint = '仅包含一起听时对方传来的歌曲临时文件，不影响正常听歌缓存与下载';
  static const togetherClearCache = '清除缓存';
  static const togetherClearCacheConfirmTitle = '清除一起听缓存？';
  static const togetherClearCacheConfirmBody =
      '只删除一起听过程中接收的歌曲临时文件，不会影响正常听歌缓存、离线下载和聊天记录。';
  static const togetherClearCacheDone = '已清除一起听缓存';
  static String togetherTransferUnavailable(String name) =>
      name.isEmpty ? '对方也无法播放这首歌' : '对方也无法播放《$name》';
  static String togetherSystemTransferDone(String name) => '已收到《$name》，正在播放';
  static const togetherSystemJoined = '加入了房间';
  static const togetherSystemLeft = '离开了房间';
  static const togetherSystemSeek = '快进到了';
  static const togetherSystemPlaySong = '点了';
  static const togetherSystemNext = '切到了下一首';
  static const togetherSystemPrevious = '切到了上一首';
  static const togetherSystemPlay = '继续播放';
  static const togetherSystemPause = '暂停了播放';

  // 发现页歌单推荐
  static const discoverRecommendedPlaylistsTitle = '推荐歌单';
  static const searchPlaylistsTitle = '相关歌单';
  static const discoverScenePlaylistsTitle = '场景歌单';
  static String discoverPlaylistFromSource(String source) => '来自 $source';

  // 本机昵称与头像
  static const accountProfileDefaultName = '听刻用户';
  static const accountProfileSetNickname = '点击设置昵称';
  static const accountProfileEditNicknameTitle = '设置昵称';
  static const accountProfileNicknameHint = '输入昵称（最多 16 个字）';
  static const accountProfileNicknameSaved = '昵称已保存';
  static const accountProfileChangeAvatar = '更换头像';
  static const accountProfileClearAvatar = '恢复默认头像';
  static const accountProfileAvatarFailed = '头像设置失败';
  static const accountProfilePlatformsTitle = '平台账号';
  static const accountProfilePlatformsHint = '网易云 / QQ音乐 / 酷狗 · 点击展开';
  static const accountProfilePlatformsTapHint = '点击展开';
  static String accountProfileLoggedInCount(int count) => '已连接 $count 个平台';
  static const accountProfilePlatformsEmpty = '未连接任何平台';

  // 听歌报告
  static const reportTitle = '听歌报告';
  static const reportBack = '返回';
  static const reportEntry = '查看听歌报告';
  static const reportEntryHint = '热力图 · 时段分布 · 歌手榜';
  static const reportTotalDuration = '累计时长';
  static const reportTotalPlays = '播放次数';
  static const reportSongCount = '听过的歌';
  static const reportActiveDays = '活跃天数';
  static const reportHeatmapTitle = '听歌热力图';
  static const reportWeekdayHeader = ['一', '二', '三', '四', '五', '六', '日'];
  static String reportMonthTitle(int year, int month) => '$year年$month月';
  static const reportPrevMonth = '上个月';
  static const reportNextMonth = '下个月';
  static String reportMonthSummary(String duration, int plays, int days) =>
      '本月 $duration · 播放 $plays 次 · 活跃 $days 天';
  static const reportMonthEmpty = '这个月没有听歌记录';
  static const reportLegendLess = '少';
  static const reportLegendMore = '多';
  static const reportWeekdayLabels = ['一', '三', '五'];
  static String reportStreak(int current, int longest) =>
      '连续 $current 天 · 最长 $longest 天';
  static String reportMonthLabel(int month) => '$month月';
  static String reportDateLabel(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  static String reportDayDetail(String day, String duration, int plays) =>
      '$day · $duration · 播放 $plays 次';
  static String reportDayEmpty(String day) => '$day · 没有听歌记录';
  static String reportDurationText(Duration value) {
    final total = value.inSeconds < 0 ? 0 : value.inSeconds;
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    if (hours > 0) {
      return minutes > 0 ? '$hours 小时 $minutes 分' : '$hours 小时';
    }
    if (minutes > 0) return '$minutes 分钟';
    return '$total 秒';
  }

  static const reportHoursTitle = '听歌时段';
  static String reportHoursPeak(int hour) => '最常在 $hour 点听歌';
  static const reportTopArtists = '常听歌手';
  static const reportTopAlbums = '常听专辑';
  static const reportPlatforms = '平台分布';
  static const reportTopSongs = '常听歌曲';
  static const reportNoData = '还没有足够的数据';
  static const reportLoadFailed = '听歌报告加载失败';
}
