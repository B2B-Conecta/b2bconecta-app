# Dot-source this file before Android commands. All tools and caches stay local.
$ErrorActionPreference = 'Stop'
$b2bRepoRoot = Split-Path -Parent $PSScriptRoot
$b2bToolRoot = Join-Path $b2bRepoRoot '.local-tools\android'
$b2bJava = Get-ChildItem -LiteralPath (Join-Path $b2bToolRoot 'java') -Directory -Filter 'jdk-17*' | Sort-Object Name -Descending | Select-Object -First 1
if (-not $b2bJava) { throw 'Java 17 no esta instalado en .local-tools/android/java.' }
$b2bFlutter = if ($env:B2B_ANDROID_FLUTTER_SDK) { $env:B2B_ANDROID_FLUTTER_SDK } else {
  Join-Path $b2bRepoRoot '.local-tools\flutter'
}
if (-not (Test-Path -LiteralPath (Join-Path $b2bFlutter 'bin\flutter.bat'))) {
  throw 'Indique B2B_ANDROID_FLUTTER_SDK con la ruta del SDK Flutter.'
}
$env:JAVA_HOME = $b2bJava.FullName
$env:ANDROID_HOME = Join-Path $b2bToolRoot 'sdk'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:ANDROID_USER_HOME = Join-Path $b2bToolRoot 'user-home'
$env:ANDROID_AVD_HOME = Join-Path $b2bToolRoot 'avd'
$env:GRADLE_USER_HOME = Join-Path $b2bToolRoot 'gradle'
$env:TEMP = Join-Path $b2bToolRoot 'tmp'
$env:TMP = $env:TEMP
$env:PUB_CACHE = Join-Path $b2bRepoRoot '.local-tools\pub-cache'
# Flutter 3.24 stores its Windows configuration under APPDATA. Keep the QA
# configuration isolated in E:, including its Android-only platform selection.
$env:APPDATA = Join-Path $env:ANDROID_USER_HOME 'flutter-config'
New-Item -ItemType Directory -Path $env:APPDATA -Force | Out-Null
$b2bFlutterSettings = [ordered]@{
  'enable-windows-desktop' = $false
  'android-sdk' = $env:ANDROID_HOME
  'jdk-dir' = $env:JAVA_HOME
}
$b2bSettingsPath = Join-Path $env:APPDATA '.flutter_settings'
$b2bSettingsJson = $b2bFlutterSettings | ConvertTo-Json
if (-not (Test-Path -LiteralPath $b2bSettingsPath) -or
    [IO.File]::ReadAllText($b2bSettingsPath) -ne $b2bSettingsJson) {
  [IO.File]::WriteAllText($b2bSettingsPath, $b2bSettingsJson, [Text.UTF8Encoding]::new($false))
}
$env:PATH = @(
  (Join-Path $b2bFlutter 'bin'),
  (Join-Path $env:JAVA_HOME 'bin'),
  (Join-Path $env:ANDROID_HOME 'platform-tools'),
  (Join-Path $env:ANDROID_HOME 'emulator'),
  (Join-Path $env:ANDROID_HOME 'cmdline-tools\latest\bin'),
  $env:PATH
) -join ';'
