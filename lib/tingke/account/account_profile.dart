import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';

const String _settingsBoxName = 'settings';
const String _nicknameKey = 'account_profile_nickname';
const String _avatarKey = 'account_profile_avatar_path';

/// 听刻本机个人资料（不联网，仅存本机）：昵称与头像。
@immutable
class AccountProfile {
  const AccountProfile({this.nickname = '', this.avatarPath = ''});

  final String nickname;
  final String avatarPath;

  AccountProfile copyWith({String? nickname, String? avatarPath}) =>
      AccountProfile(
        nickname: nickname ?? this.nickname,
        avatarPath: avatarPath ?? this.avatarPath,
      );
}

abstract class AccountProfileStore {
  AccountProfile read();
  Future<void> write(AccountProfile profile);
}

class HiveAccountProfileStore implements AccountProfileStore {
  const HiveAccountProfileStore();

  @override
  AccountProfile read() {
    try {
      final box = Hive.box(_settingsBoxName);
      final nickname = box.get(_nicknameKey);
      final avatar = box.get(_avatarKey);
      return AccountProfile(
        nickname: nickname is String ? nickname : '',
        avatarPath: avatar is String ? avatar : '',
      );
    } catch (e) {
      debugPrint('AccountProfileStore read failed: $e');
      return const AccountProfile();
    }
  }

  @override
  Future<void> write(AccountProfile profile) async {
    try {
      final box = Hive.box(_settingsBoxName);
      await box.put(_nicknameKey, profile.nickname);
      await box.put(_avatarKey, profile.avatarPath);
    } catch (e) {
      debugPrint('AccountProfileStore write failed: $e');
    }
  }
}

class MemoryAccountProfileStore implements AccountProfileStore {
  MemoryAccountProfileStore([this._profile = const AccountProfile()]);

  AccountProfile _profile;

  @override
  AccountProfile read() => _profile;

  @override
  Future<void> write(AccountProfile profile) async {
    _profile = profile;
  }
}

final accountProfileStoreProvider = Provider<AccountProfileStore>(
  (ref) => const HiveAccountProfileStore(),
);

class AccountProfileNotifier extends StateNotifier<AccountProfile> {
  AccountProfileNotifier(this._store) : super(_store.read());

  final AccountProfileStore _store;

  void setNickname(String raw) {
    final nickname = raw.trim();
    if (nickname == state.nickname) return;
    state = state.copyWith(nickname: nickname);
    unawaited(_store.write(state));
  }

  /// 把选中的图片复制到应用目录并更新头像；失败返回 false。
  Future<bool> setAvatarFromFile(String sourcePath) async {
    try {
      final source = File(sourcePath);
      if (!source.existsSync()) return false;
      final support = await getApplicationSupportDirectory();
      final dir = Directory('${support.path}${Platform.pathSeparator}profile');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final ext = source.path.contains('.')
          ? source.path.substring(source.path.lastIndexOf('.'))
          : '.png';
      final target = File('${dir.path}${Platform.pathSeparator}avatar$ext');
      await source.copy(target.path);
      state = state.copyWith(avatarPath: target.path);
      await _store.write(state);
      return true;
    } catch (e) {
      debugPrint('AccountProfileNotifier setAvatarFromFile failed: $e');
      return false;
    }
  }

  Future<void> clearAvatar() async {
    final old = state.avatarPath;
    state = state.copyWith(avatarPath: '');
    await _store.write(state);
    try {
      if (old.isNotEmpty) {
        final file = File(old);
        if (file.existsSync()) file.deleteSync();
      }
    } catch (_) {}
  }
}

final accountProfileProvider =
    StateNotifierProvider<AccountProfileNotifier, AccountProfile>(
      (ref) => AccountProfileNotifier(ref.read(accountProfileStoreProvider)),
    );
