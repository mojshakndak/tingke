import 'dart:math';

import 'package:hive_flutter/hive_flutter.dart';

/// 游客身份：不需要账号，只在本机保存一个随机 clientId 和上次使用的昵称。
abstract class TogetherIdentityStore {
  Future<String> clientId();

  Future<String> nickname();

  Future<void> saveNickname(String nickname);
}

class HiveTogetherIdentityStore implements TogetherIdentityStore {
  static const String boxName = 'tingke_together_prefs';
  static const String _clientIdKey = 'clientId';
  static const String _nicknameKey = 'nickname';

  @override
  Future<String> clientId() async {
    final box = await Hive.openBox<dynamic>(boxName);
    final existing = box.get(_clientIdKey)?.toString() ?? '';
    if (existing.isNotEmpty) return existing;
    final generated = generateClientId();
    await box.put(_clientIdKey, generated);
    return generated;
  }

  @override
  Future<String> nickname() async {
    final box = await Hive.openBox<dynamic>(boxName);
    return box.get(_nicknameKey)?.toString() ?? '';
  }

  @override
  Future<void> saveNickname(String nickname) async {
    final box = await Hive.openBox<dynamic>(boxName);
    await box.put(_nicknameKey, nickname);
  }

  static String generateClientId() {
    final random = Random();
    final buffer = StringBuffer();
    for (var i = 0; i < 16; i++) {
      buffer.write(random.nextInt(16).toRadixString(16));
    }
    return buffer.toString();
  }
}

class InMemoryTogetherIdentityStore implements TogetherIdentityStore {
  InMemoryTogetherIdentityStore({String? clientId, String nickname = ''})
    : storedClientId =
          clientId ?? HiveTogetherIdentityStore.generateClientId(),
      storedNickname = nickname;

  final String storedClientId;
  String storedNickname;

  @override
  Future<String> clientId() async => storedClientId;

  @override
  Future<String> nickname() async => storedNickname;

  @override
  Future<void> saveNickname(String nickname) async {
    storedNickname = nickname;
  }
}
