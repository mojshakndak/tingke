import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:tingke/core/design/design_tokens.dart';
import 'package:tingke/core/theme/app_radius.dart';
import 'package:tingke/core/utils/snackbar_helper.dart';
import 'package:tingke/core/widgets/song_row.dart';
import 'package:tingke/features/auth/presentation/providers/auth_provider.dart';
import 'package:tingke/features/library/l10n/playlist_import_strings.dart';
import 'package:tingke/features/library/presentation/pages/import_playlist_page.dart';
import 'package:tingke/features/library/presentation/providers/likes_provider.dart';
import 'package:tingke/features/library/presentation/providers/my_playlists_provider.dart';
import 'package:tingke/features/library/presentation/providers/platform_playlists_provider.dart';
import 'package:tingke/features/library/presentation/widgets/playlist_name_dialog.dart';
import 'package:tingke/features/player/presentation/providers/player_provider.dart';
import 'package:tingke/features/stats/presentation/providers/listening_stats_provider.dart';
import 'package:tingke/models/artist.dart';
import 'package:tingke/models/platform_type.dart';
import 'package:tingke/models/playlist.dart';
import 'package:tingke/models/song.dart';
import 'package:tingke/models/user.dart';

import '../l10n/playlist_strings.dart';
import '../glass/tingke_glass.dart';
import '../l10n/tingke_strings.dart';
import 'account_profile.dart';

/// 打开歌单歌曲弹层：账号页的歌单与发现页的歌单推荐共用同一套展示
/// （标题 + 随机播放/播放全部 + 复制到本地 + 可滚动歌曲列表）。
Future<void> showPlaylistSongsSheet(
  BuildContext context, {
  required String title,
  required Future<List<Song>> songsFuture,
  String? copyName,
  String? localPlaylistId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) => SizedBox(
      height: MediaQuery.sizeOf(sheetContext).height * 0.82,
      child: _SongsSheet(
        title: title,
        songsFuture: songsFuture,
        copyName: copyName,
        localPlaylistId: localPlaylistId,
      ),
    ),
  );
}

class TingkeAccountPage extends ConsumerStatefulWidget {
  const TingkeAccountPage({super.key});

  @override
  ConsumerState<TingkeAccountPage> createState() => _TingkeAccountPageState();
}

class _TingkeAccountPageState extends ConsumerState<TingkeAccountPage> {
  @override
  void initState() {
    super.initState();
    ref.listenManual(authProvider, (previous, next) {
      for (final platform in PlatformType.musicServices) {
        final wasLoggedIn = previous?.isLoggedIn(platform) ?? false;
        final nowLoggedIn = next.isLoggedIn(platform);
        if (!wasLoggedIn && nowLoggedIn) {
          scheduleMicrotask(() {
            if (!mounted) return;
            if (ref.read(authProvider).isLoggedIn(platform)) {
              _afterLogin(platform);
            }
          });
        }
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = ref.read(authProvider);
      for (final platform in PlatformType.musicServices) {
        if (auth.isLoggedIn(platform)) {
          _afterLogin(platform);
        }
      }
    });
  }

  void _afterLogin(PlatformType platform) {
    unawaited(
      ref.read(platformPlaylistsProvider.notifier).loadPlatform(platform),
    );
  }

  Future<void> _logout(PlatformType platform) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(Tk.logoutConfirmTitleFor(platform.displayName)),
        content: Text(Tk.logoutConfirmBodyFor(platform.displayName)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(Tk.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(Tk.logoutAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(authProvider.notifier).logout(platform);
    if (!mounted) return;
    _afterLogin(platform);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final auth = ref.watch(authProvider);
    return DefaultTabController(
      length: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              Tk.accountTitle,
              style: textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: _ProfileCard(),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TingkeGlassPanel(
              padding: EdgeInsets.zero,
              child: ExpansionTile(
                key: const Key('account-platforms-expansion'),
                initiallyExpanded: false,
                shape: const Border(),
                collapsedShape: const Border(),
                leading: Icon(
                  Icons.link_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: const Text(Tk.accountProfilePlatformsTitle),
                subtitle: Text(
                  _loggedInCount(auth) > 0
                      ? '${Tk.accountProfileLoggedInCount(_loggedInCount(auth))} · ${Tk.accountProfilePlatformsTapHint}'
                      : Tk.accountProfilePlatformsHint,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                children: [
                  for (final platform in PlatformType.musicServices) ...[
                    _AccountCard(
                      platform: platform,
                      auth: auth,
                      user: auth.userFor(platform),
                      onLogin: () => context.push('/login/${platform.name}'),
                      onLogout: () => _logout(platform),
                    ),
                    if (platform != PlatformType.musicServices.last)
                      const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          const TabBar(
            tabs: [
              Tab(text: Tk.tabFavorites),
              Tab(text: Tk.tabPlaylists),
              Tab(text: Tk.tabRanking),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: const [_FavoritesTab(), _PlaylistsTab(), _RankingTab()],
            ),
          ),
        ],
      ),
    );
  }
}

int _loggedInCount(AuthState auth) =>
    PlatformType.musicServices.where(auth.isLoggedIn).length;

/// 设置昵称弹窗：自己持有 TextEditingController，关闭动画结束后随路由一起销毁，
/// 避免在外面 await 之后立刻 dispose 导致退场动画还在引用已释放的 controller。
class _NicknameDialog extends StatefulWidget {
  const _NicknameDialog({required this.initial});

  final String initial;

  @override
  State<_NicknameDialog> createState() => _NicknameDialogState();
}

class _NicknameDialogState extends State<_NicknameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(Tk.accountProfileEditNicknameTitle),
      content: TextField(
        key: const Key('account-nickname-input'),
        controller: _controller,
        maxLength: 16,
        autofocus: true,
        decoration: const InputDecoration(
          hintText: Tk.accountProfileNicknameHint,
        ),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(Tk.cancel),
        ),
        FilledButton(
          key: const Key('account-nickname-save'),
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text(Tk.save),
        ),
      ],
    );
  }
}

/// 听刻本机昵称与头像卡片：三端平台账号折叠在它下方。
class _ProfileCard extends ConsumerWidget {
  const _ProfileCard();

  Future<void> _editNickname(BuildContext context, WidgetRef ref) async {
    final notifier = ref.read(accountProfileProvider.notifier);
    final saved = await showDialog<String>(
      context: context,
      builder: (_) =>
          _NicknameDialog(initial: ref.read(accountProfileProvider).nickname),
    );
    if (saved == null) return;
    notifier.setNickname(saved);
    if (context.mounted) {
      showSuccessSnackBar(context, Tk.accountProfileNicknameSaved);
    }
  }

  Future<void> _pickAvatar(BuildContext context, WidgetRef ref) async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.image,
        allowMultiple: false,
      );
      final path = result?.files.singleOrNull?.path;
      if (path == null || path.isEmpty) return;
      final ok = await ref
          .read(accountProfileProvider.notifier)
          .setAvatarFromFile(path);
      if (!ok && context.mounted) {
        showErrorSnackBar(context, Tk.accountProfileAvatarFailed);
      }
    } catch (_) {
      if (context.mounted) {
        showErrorSnackBar(context, Tk.accountProfileAvatarFailed);
      }
    }
  }

  Future<void> _showAvatarActions(BuildContext context, WidgetRef ref) async {
    final profile = ref.read(accountProfileProvider);
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text(Tk.accountProfileChangeAvatar),
              onTap: () => Navigator.of(sheetContext).pop('pick'),
            ),
            if (profile.avatarPath.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.person_outline_rounded),
                title: const Text(Tk.accountProfileClearAvatar),
                onTap: () => Navigator.of(sheetContext).pop('clear'),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    if (action == 'pick') {
      await _pickAvatar(context, ref);
    } else if (action == 'clear') {
      await ref.read(accountProfileProvider.notifier).clearAvatar();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(accountProfileProvider);
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final nickname = profile.nickname.trim();
    final avatarFile = profile.avatarPath.isNotEmpty
        ? File(profile.avatarPath)
        : null;
    final hasAvatar = avatarFile != null && avatarFile.existsSync();
    return TingkeGlassPanel(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
        child: Row(
          children: [
            GestureDetector(
              key: const Key('account-avatar-button'),
              onTap: () => unawaited(_showAvatarActions(context, ref)),
              child: CircleAvatar(
                radius: 30,
                backgroundColor: cs.primary.withValues(alpha: 0.15),
                backgroundImage: hasAvatar ? FileImage(avatarFile) : null,
                child: hasAvatar
                    ? null
                    : Icon(Icons.person_rounded, size: 30, color: cs.primary),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: InkWell(
                key: const Key('account-nickname-button'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => unawaited(_editNickname(context, ref)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              nickname.isEmpty
                                  ? Tk.accountProfileDefaultName
                                  : nickname,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            Icons.edit_outlined,
                            size: 16,
                            color: cs.onSurfaceVariant,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        nickname.isEmpty
                            ? Tk.accountProfileSetNickname
                            : Tk.accountProfilePlatformsHint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.platform,
    required this.auth,
    required this.user,
    required this.onLogin,
    required this.onLogout,
  });

  final PlatformType platform;
  final AuthState auth;
  final User? user;
  final VoidCallback onLogin;
  final Future<void> Function() onLogout;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final loggedIn = user != null;
    final nickname = user?.nickname.trim() ?? '';
    final avatar = user?.avatarUrl;
    return TingkeGlassPanel(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: loggedIn
                  ? cs.primary.withValues(alpha: 0.15)
                  : cs.surfaceContainerHighest,
              foregroundImage: avatar == null || avatar.isEmpty
                  ? null
                  : NetworkImage(avatar),
              child: Icon(
                loggedIn ? Icons.person_rounded : Icons.person_outline_rounded,
                color: loggedIn ? cs.primary : cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: auth.restoring && !loggedIn
                  ? Row(
                      children: [
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 8),
                        Text(Tk.connecting, style: textTheme.bodyMedium),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          loggedIn
                              ? (nickname.isEmpty
                                    ? Tk.accountTitleFor(platform.displayName)
                                    : nickname)
                              : Tk.accountTitleFor(platform.displayName),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          loggedIn
                              ? '${platform.displayName} · ${Tk.connected}'
                              : '${Tk.notConnected} · ${Tk.localMode}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
            ),
            const SizedBox(width: 6),
            if (loggedIn)
              TextButton(
                onPressed: () => unawaited(onLogout()),
                child: const Text(Tk.logout),
              )
            else if (!auth.restoring)
              FilledButton.icon(
                onPressed: onLogin,
                icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                label: Text(Tk.loginFor(platform.displayName)),
              ),
          ],
        ),
      ),
    );
  }
}

class _FavoritesTab extends ConsumerWidget {
  const _FavoritesTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final state = ref.watch(likesProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Text(
            Tk.favoritesCount(state.songs.length),
            style: textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
        ),
        if (state.error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: _InlineMessage(
              message: state.error!,
              color: cs.errorContainer,
              textColor: cs.onErrorContainer,
            ),
          ),
        Expanded(
          child: SongListGlassBackdrop(
            child: CustomScrollView(
              slivers: [
                if (state.isLoading && state.songs.isEmpty)
                  const SliverToBoxAdapter(child: LinearProgressIndicator())
                else if (state.songs.isEmpty)
                  const SliverToBoxAdapter(
                    child: _EmptyState(
                      icon: Icons.favorite_border_rounded,
                      title: Tk.favoritesEmptyTitle,
                      body: Tk.favoritesEmptyBody,
                    ),
                  )
                else
                  _songList(ref, state.songs),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 28 + MediaQuery.paddingOf(context).bottom,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _songList(WidgetRef ref, List<Song> songs) => SliverList.builder(
    itemCount: songs.length,
    itemBuilder: (context, index) {
      final song = songs[index];
      return SongRow(
        key: ValueKey('favorite-local-${song.platform.name}-${song.id}'),
        song: song,
        index: index + 1,
        glassStyle: true,
        showPlatformBadge: true,
        showLikeButton: true,
        onTap: () => unawaited(
          ref
              .read(playerProvider.notifier)
              .playPlaylist(songs, startIndex: index),
        ),
      );
    },
  );
}

class _PlaylistsTab extends ConsumerWidget {
  const _PlaylistsTab();

  Future<void> _refresh(WidgetRef ref, Set<PlatformType> loggedIn) async {
    await ref.read(myPlaylistsProvider.notifier).load();
    for (final platform in loggedIn) {
      await ref.read(platformPlaylistsProvider.notifier).loadPlatform(platform);
    }
  }

  Widget _remotePlatformBlock(
    BuildContext context,
    WidgetRef ref,
    PlatformType platform,
    PlatformPlaylistsState remote,
    bool loggedIn,
  ) {
    final cs = Theme.of(context).colorScheme;
    final playlists = remote.playlistsFor(platform);
    final loading = remote.isLoadingFor(platform);
    final error = remote.errorsByPlatform[platform];
    if (!loggedIn) {
      return _HintCard(text: Tk.noPlatformPlaylists(platform.displayName));
    }
    if (loading && playlists.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(18),
        child: LinearProgressIndicator(),
      );
    }
    if (error != null && playlists.isEmpty) {
      return _InlineMessage(
        message: error,
        color: cs.errorContainer,
        textColor: cs.onErrorContainer,
      );
    }
    if (playlists.isEmpty) {
      return _HintCard(text: Tk.platformPlaylistsEmpty(platform.displayName));
    }
    return TingkeGlassPanel(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < playlists.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 56),
            ListTile(
              leading: Icon(Icons.cloud_queue_rounded, color: cs.tertiary),
              title: Text(
                playlists[i].name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${platform.displayName} · ${Tk.playlistSongCount(playlists[i].songCount)}',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _openRemote(context, ref, playlists[i]),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _import(BuildContext context) async {
    final saved = await Navigator.of(context).push<Playlist>(
      MaterialPageRoute(
        builder: (_) => const ImportPlaylistPage(playlistSavedResult: true),
      ),
    );
    if (!context.mounted || saved == null) return;
    // The import writes through the same provider watched below, so the item
    // is already in this list. Avoid a second read racing with the save.
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text(PlaylistImportStrings.saved)),
      );
  }

  void _openLocal(BuildContext context, WidgetRef ref, Playlist playlist) {
    final future = ref.read(myPlaylistsProvider.notifier).getSongs(playlist.id);
    unawaited(
      showPlaylistSongsSheet(
        context,
        title: playlist.name,
        songsFuture: future,
        localPlaylistId: playlist.id,
      ),
    );
  }

  Future<void> _renameLocal(
    BuildContext context,
    WidgetRef ref,
    Playlist playlist,
  ) async {
    final name = await showPlaylistNameDialog(
      context,
      title: TingkePlaylistStrings.rename,
      initialName: playlist.name,
    );
    if (!context.mounted || name == null || name == playlist.name) return;
    final ok = await ref
        .read(myPlaylistsProvider.notifier)
        .renamePlaylist(playlist.id, name);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? TingkePlaylistStrings.renamed
                : TingkePlaylistStrings.renameFailed,
          ),
        ),
      );
  }

  void _openRemote(BuildContext context, WidgetRef ref, Playlist playlist) {
    final future = ref
        .read(platformPlaylistsProvider.notifier)
        .loadSongs(playlist);
    unawaited(
      showPlaylistSongsSheet(
        context,
        title: playlist.name,
        songsFuture: future,
        copyName: playlist.name,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final my = ref.watch(myPlaylistsProvider);
    final remote = ref.watch(platformPlaylistsProvider);
    final auth = ref.watch(authProvider);
    final loggedIn = <PlatformType>{
      for (final platform in PlatformType.musicServices)
        if (auth.isLoggedIn(platform)) platform,
    };
    return RefreshIndicator(
      onRefresh: () => _refresh(ref, loggedIn),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          32 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  Tk.tabPlaylists,
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: () => unawaited(_import(context)),
                icon: const Icon(Icons.playlist_add_rounded, size: 19),
                label: const Text(Tk.playlistsImport),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: Tk.playlistsRefresh,
                onPressed: () => unawaited(_refresh(ref, loggedIn)),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _SectionTitle(
            icon: Icons.library_music_outlined,
            text: Tk.myPlaylists,
          ),
          const SizedBox(height: 6),
          if (my.isLoading && my.playlists.isEmpty)
            const Padding(
              padding: EdgeInsets.all(18),
              child: LinearProgressIndicator(),
            )
          else if (my.error != null && my.playlists.isEmpty)
            _InlineMessage(
              message: my.error!,
              color: cs.errorContainer,
              textColor: cs.onErrorContainer,
            )
          else if (my.playlists.isEmpty)
            _HintCard(text: Tk.noMyPlaylists)
          else
            TingkeGlassPanel(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < my.playlists.length; i++) ...[
                    if (i > 0) const Divider(height: 1, indent: 56),
                    ListTile(
                      leading: Icon(
                        Icons.queue_music_rounded,
                        color: cs.primary,
                      ),
                      title: Text(
                        my.playlists[i].name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${Tk.localPlaylistTag} · ${Tk.playlistSongCount(my.playlists[i].songCount)}',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _openLocal(context, ref, my.playlists[i]),
                      onLongPress: () => unawaited(
                        _renameLocal(context, ref, my.playlists[i]),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          for (final platform in PlatformType.musicServices) ...[
            const SizedBox(height: 20),
            _SectionTitle(
              icon: Icons.cloud_outlined,
              text: Tk.platformPlaylists(platform.displayName),
            ),
            const SizedBox(height: 6),
            _remotePlatformBlock(
              context,
              ref,
              platform,
              remote,
              loggedIn.contains(platform),
            ),
          ],
        ],
      ),
    );
  }
}

class _SongsSheet extends ConsumerStatefulWidget {
  const _SongsSheet({
    required this.title,
    required this.songsFuture,
    this.copyName,
    this.localPlaylistId,
  });

  final String title;
  final Future<List<Song>> songsFuture;
  final String? copyName;
  final String? localPlaylistId;

  @override
  ConsumerState<_SongsSheet> createState() => _SongsSheetState();
}

class _SongsSheetState extends ConsumerState<_SongsSheet> {
  final _removed = <String>{};
  String? _revealedSong;
  String? _editMessage;
  bool _working = false;

  static String _key(Song song) => '${song.platform.name}:${song.id}';

  Future<void> _editSong(Song song, {required bool remove}) async {
    if (_working) return;
    final localId = widget.localPlaylistId;
    if (localId == null) return;
    setState(() => _working = true);
    final String? message;
    if (remove) {
      final ok = await ref
          .read(myPlaylistsProvider.notifier)
          .removeSong(localId, song);
      if (!mounted) return;
      if (ok) _removed.add(_key(song));
      message = ok
          ? TingkePlaylistStrings.removedSong
          : TingkePlaylistStrings.removeFailed;
    } else {
      final result = await ref
          .read(likesProvider.notifier)
          .setLike(song, liked: true);
      if (!mounted) return;
      message = switch (result.change) {
        LikeChange.added => Tk.localFavoriteAdded,
        LikeChange.alreadySet => TingkePlaylistStrings.alreadyFavorite,
        LikeChange.failed => result.error ?? Tk.unknownError,
        _ => null,
      };
    }
    setState(() {
      _working = false;
      _revealedSong = null;
      _editMessage = message;
    });
  }

  Widget _feedback(String message) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
    child: Semantics(liveRegion: true, child: Text(message)),
  );

  void _play(
    BuildContext context,
    WidgetRef ref,
    List<Song> songs, {
    bool shuffled = false,
  }) {
    if (songs.isEmpty) return;
    final notifier = ref.read(playerProvider.notifier);
    Navigator.of(context).pop();
    if (shuffled) {
      unawaited(notifier.playShuffled(songs));
    } else {
      unawaited(notifier.playPlaylist(songs));
    }
  }

  Future<void> _copy(
    BuildContext context,
    WidgetRef ref,
    List<Song> songs,
  ) async {
    final name = widget.copyName;
    if (name == null || songs.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final created = await ref
        .read(myPlaylistsProvider.notifier)
        .copySongsToLocal(name: Tk.copyName(name), songs: songs);
    if (!context.mounted) return;
    Navigator.of(context).pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            created == null ? Tk.copyFailed : Tk.copiedToLocal(created.name),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return FutureBuilder<List<Song>>(
      future: widget.songsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Column(
            children: [
              _sheetHeader(context, widget.title, null),
              const Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text(Tk.playlistLoading),
                    ],
                  ),
                ),
              ),
            ],
          );
        }
        if (snapshot.hasError) {
          return Column(
            children: [
              _sheetHeader(context, widget.title, null),
              const Expanded(
                child: _EmptyState(
                  icon: Icons.error_outline_rounded,
                  title: Tk.playlistLoadFailed,
                  body: '',
                ),
              ),
            ],
          );
        }
        final songs = (snapshot.data ?? const <Song>[])
            .where((song) => !_removed.contains(_key(song)))
            .toList();
        if (songs.isEmpty) {
          return Column(
            children: [
              _sheetHeader(context, widget.title, null),
              if (_editMessage != null) _feedback(_editMessage!),
              const Expanded(
                child: _EmptyState(
                  icon: Icons.music_off_outlined,
                  title: Tk.playlistEmpty,
                  body: '',
                ),
              ),
            ],
          );
        }
        return Column(
          children: [
            _sheetHeader(context, widget.title, songs.length),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () =>
                          _play(context, ref, songs, shuffled: true),
                      icon: const Icon(Icons.shuffle_rounded, size: 18),
                      label: const Text(Tk.shufflePlay),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _play(context, ref, songs),
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      label: const Text(Tk.playAll),
                    ),
                  ),
                  if (widget.copyName != null) ...[
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: Tk.copyToLocal,
                      onPressed: () => unawaited(_copy(context, ref, songs)),
                      icon: const Icon(Icons.library_add_outlined),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  widget.localPlaylistId == null
                      ? Tk.playlistSongCount(songs.length)
                      : TingkePlaylistStrings.swipeHint,
                  style: textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            if (_editMessage != null) _feedback(_editMessage!),
            Expanded(
              child: SongListGlassBackdrop(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
                  itemCount: songs.length,
                  itemBuilder: (context, index) {
                    final song = songs[index];
                    final key = _key(song);
                    final row = SongRow(
                      song: song,
                      index: index + 1,
                      glassStyle: true,
                      onTap: () {
                        if (_working) return;
                        if (_revealedSong != null) {
                          setState(() => _revealedSong = null);
                          return;
                        }
                        final notifier = ref.read(playerProvider.notifier);
                        Navigator.of(context).pop();
                        unawaited(
                          notifier.playPlaylist(songs, startIndex: index),
                        );
                      },
                    );
                    if (widget.localPlaylistId == null) return row;
                    return _SwipePlaylistSong(
                      key: ValueKey('playlist-song-$key'),
                      revealed: _revealedSong == key,
                      onReveal: () => setState(() {
                        _revealedSong = key;
                        _editMessage = null;
                      }),
                      onClose: () => setState(() {
                        if (_revealedSong == key) _revealedSong = null;
                      }),
                      onDelete: _working
                          ? null
                          : () => unawaited(_editSong(song, remove: true)),
                      onFavorite: _working
                          ? null
                          : () => unawaited(_editSong(song, remove: false)),
                      child: row,
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _sheetHeader(BuildContext context, String title, int? count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (count != null)
                  Text(
                    Tk.playlistSongCount(count),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: Tk.close,
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }
}

/// Right swipe only reveals controls; releasing a swipe never modifies data.
class _SwipePlaylistSong extends StatefulWidget {
  const _SwipePlaylistSong({
    super.key,
    required this.revealed,
    required this.onReveal,
    required this.onClose,
    required this.onDelete,
    required this.onFavorite,
    required this.child,
  });

  final bool revealed;
  final VoidCallback onReveal;
  final VoidCallback onClose;
  final VoidCallback? onDelete;
  final VoidCallback? onFavorite;
  final Widget child;

  @override
  State<_SwipePlaylistSong> createState() => _SwipePlaylistSongState();
}

class _SwipePlaylistSongState extends State<_SwipePlaylistSong> {
  static const _actionWidth = 80.0;
  static const _revealWidth = 2 * _actionWidth;
  double? _dragOffset;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tokens = DesignTokens.of(context);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final offset = _dragOffset ?? (widget.revealed ? _revealWidth : 0.0);
    return ClipRect(
      child: Stack(
        children: [
          if (offset > 0)
            Positioned(
              top: 4,
              bottom: 4,
              left: 12,
              width: _revealWidth,
              child: ClipRRect(
                borderRadius: AppRadius.lgAll,
                child: Row(
                  children: [
                    for (final (text, action, background, foreground) in [
                      (
                        TingkePlaylistStrings.deleteSong,
                        widget.onDelete,
                        colors.errorContainer,
                        colors.onErrorContainer,
                      ),
                      (
                        TingkePlaylistStrings.favoriteSong,
                        widget.onFavorite,
                        colors.primaryContainer,
                        colors.onPrimaryContainer,
                      ),
                    ])
                      SizedBox(
                        width: _actionWidth,
                        height: double.infinity,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            backgroundColor: background,
                            foregroundColor: foreground,
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            shape: const RoundedRectangleBorder(),
                          ),
                          onPressed: widget.revealed ? action : null,
                          child: Text(
                            text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: offset),
            duration: _dragOffset != null || reduceMotion
                ? Duration.zero
                : tokens.fast,
            curve: tokens.standardCurve,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) =>
                  setState(() => _dragOffset = offset),
              onHorizontalDragUpdate: (details) => setState(() {
                _dragOffset = ((_dragOffset ?? offset) + details.delta.dx)
                    .clamp(0.0, _revealWidth)
                    .toDouble();
              }),
              onHorizontalDragCancel: () => setState(() => _dragOffset = null),
              onHorizontalDragEnd: (details) {
                final velocity = details.primaryVelocity ?? 0;
                final reveal =
                    velocity > 450 ||
                    (velocity >= -450 &&
                        (_dragOffset ?? offset) >= _revealWidth / 2);
                setState(() => _dragOffset = null);
                (reveal ? widget.onReveal : widget.onClose)();
              },
              // The row paints its own translucent glass plate. An opaque
              // Material here would cover the list backdrop and kill the glass.
              child: Material(
                type: MaterialType.transparency,
                child: widget.child,
              ),
            ),
            // Shrink the card's available width instead of pushing it past the
            // right edge: the trailing rounded corner stays visible and the
            // action buttons remain inside the same inset at full reveal.
            builder: (context, animatedOffset, child) => Padding(
              padding: EdgeInsets.only(left: animatedOffset),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

class _RankingTab extends ConsumerWidget {
  const _RankingTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final state = ref.watch(listeningStatsProvider);
    final entries = state.topSongs.take(100).toList(growable: false);
    if (state.isLoading && entries.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.error != null && entries.isEmpty) {
      return _EmptyState(
        icon: Icons.error_outline_rounded,
        title: state.error!,
        body: '',
        action: TextButton(
          onPressed: () =>
              unawaited(ref.read(listeningStatsProvider.notifier).load()),
          child: const Text(Tk.retry),
        ),
      );
    }
    final rankedSongs = [
      for (final entry in entries)
        Song(
          id: entry.songId,
          platform: entry.platform,
          name: entry.songName.isEmpty ? Tk.unknownSong : entry.songName,
          artists: [
            Artist(
              id: '',
              name: entry.artistNames.isEmpty
                  ? Tk.unknownArtist
                  : entry.artistNames,
            ),
          ],
          // 排行榜条目以前没带封面，列表只能显示占位图标；现在从听歌统计里
          // 带上本地歌曲元数据保存的专辑封面。
          coverUrl: entry.coverUrl,
        ),
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      Tk.rankingHint,
                      style: textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: cs.secondaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      Tk.topBadge,
                      style: textTheme.labelSmall?.copyWith(
                        color: cs.onSecondaryContainer,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ],
              ),
              if (entries.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  '${Tk.totalPlayCount(state.totalPlayCount)} · ${Tk.rankingDistinct(entries.length)}',
                  style: textTheme.bodySmall?.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
        // 完整听歌报告（热力图 / 时段 / 歌手榜 / 平台分布）的入口。
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: GestureDetector(
            key: const Key('open-listening-report'),
            behavior: HitTestBehavior.opaque,
            onTap: () => unawaited(context.push('/report')),
            child: TingkeGlassPanel(
              radius: 18,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Icon(Icons.insights_rounded, size: 20, color: cs.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          Tk.reportEntry,
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          Tk.reportEntryHint,
                          style: textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: cs.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: entries.isEmpty
              ? const _EmptyState(
                  icon: Icons.emoji_events_outlined,
                  title: Tk.rankingEmptyTitle,
                  body: Tk.rankingEmptyBody,
                )
              : SongListGlassBackdrop(
                  child: ListView.builder(
                    padding: EdgeInsets.fromLTRB(
                      0,
                      2,
                      0,
                      28 + MediaQuery.paddingOf(context).bottom,
                    ),
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      final topThree = index < 3;
                      final song = rankedSongs[index];
                      return SongRow(
                        song: song,
                        index: index + 1,
                        glassStyle: true,
                        indexColor: topThree ? cs.primary : null,
                        trailing: [
                          Padding(
                            padding: const EdgeInsets.only(left: 8, right: 4),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  Tk.playCount(entry.playCount),
                                  style: textTheme.titleSmall?.copyWith(
                                    color: cs.primary,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  _formatListenDuration(entry.listenDuration),
                                  style: textTheme.labelSmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        onTap: () {
                          unawaited(
                            ref
                                .read(playerProvider.notifier)
                                .playPlaylist(rankedSongs, startIndex: index),
                          );
                        },
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 19, color: cs.primary),
        const SizedBox(width: 6),
        Text(
          text,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

class _HintCard extends StatelessWidget {
  const _HintCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: cs.onSurfaceVariant, height: 1.45),
      ),
    );
  }
}

class _InlineMessage extends StatelessWidget {
  const _InlineMessage({
    required this.message,
    required this.color,
    required this.textColor,
  });

  final String message;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        message,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: textColor, height: 1.4),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 46, color: cs.outline),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                body,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant, height: 1.5),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 8), action!],
          ],
        ),
      ),
    );
  }
}

String _formatListenDuration(Duration value) {
  final total = value.inSeconds < 0 ? 0 : value.inSeconds;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  if (hours > 0) {
    return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
}
