import 'package:flutter/services.dart';

/// Opens the platform's official web login page inside the app (Android
/// WebView) and returns the resulting cookie string.
class WebLoginBridge {
  WebLoginBridge._();

  static const MethodChannel _channel = MethodChannel(
    'com.tingke.music/web_login',
  );

  static Future<String?> login({
    required String url,
    required String cookieUrl,
    required String requiredCookie,
    required String title,
    bool autoClickLogin = false,
  }) async {
    try {
      return await _channel.invokeMethod<String>('login', <String, dynamic>{
        'url': url,
        'cookieUrl': cookieUrl,
        'requiredCookie': requiredCookie,
        'title': title,
        'autoClickLogin': autoClickLogin,
      });
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      throw Exception(error.message ?? error.code);
    }
  }
}
