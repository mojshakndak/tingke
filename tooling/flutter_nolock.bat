@ECHO off
REM Tingke build helper: Gradle invokes Flutter while the outer flutter.bat
REM still owns flutter.bat.lock. Calling the same Dart entrypoint directly
REM avoids the nested batch lock deadlock on this machine.
SETLOCAL
SET "FLUTTER_ROOT=D:\Project\dsh\.tools\flutter"
SET "FLUTTER_ALREADY_LOCKED=true"
SET "FLUTTER_SUPPRESS_ANALYTICS=true"
SET "APPDATA=D:\Project\dsh\.tmp\appdata"
"%FLUTTER_ROOT%\bin\cache\dart-sdk\bin\dart.exe" --packages="%FLUTTER_ROOT%\packages\flutter_tools\.dart_tool\package_config.json" "%FLUTTER_ROOT%\bin\cache\flutter_tools.snapshot" %*
EXIT /B %ERRORLEVEL%
