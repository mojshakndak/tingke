# 听刻本机维护

从工程目录 `D:\Project\dsh\tingkenew` 运行，沿用同一台电脑的工具和缓存。以下步骤不会安装到手机。

```powershell
$root = 'D:\Project\dsh'
# Android SDK 随本机工具放在工作区内，与 android\local.properties 的 sdk.dir 一致。
$env:ANDROID_HOME = "$root\Android\SDK"
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:ANDROID_USER_HOME = "$root\.android-home"
$env:GRADLE_USER_HOME = "$root\.gradle-fresh"
$env:JAVA_HOME = "$root\.tools\jdk17\jdk-17.0.21.1+2"
$env:PUB_CACHE = "$root\.tmp\tingkenew-pub-cache"
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
$env:TEMP = "$root\.tmp"
$env:TMP = $env:TEMP
$env:TINGKE_FLUTTER_BAT = Join-Path $PWD 'tooling\flutter_nolock.bat'
& $env:TINGKE_FLUTTER_BAT config --jdk-dir="$env:JAVA_HOME"
& $env:TINGKE_FLUTTER_BAT pub get --offline --enforce-lockfile
& $env:TINGKE_FLUTTER_BAT analyze --no-pub
& $env:TINGKE_FLUTTER_BAT test --no-pub -j 1
& $env:TINGKE_FLUTTER_BAT build apk --debug --no-pub --target-platform android-arm64
```

检查应用 ID、签名、版本和两类 16 KB 对齐后，才能把新包用于后续真机测试。旧版桌面小组件如失效，可重新添加；旧歌单链接仍可复制到应用内导入，旧文件格式只读兼容。新版数据库第一次启动时复制旧库，确保已提交但尚未合并的记录也进入新库。
