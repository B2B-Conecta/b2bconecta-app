[CmdletBinding()]
param([string]$Apk = 'build/app/outputs/flutter-apk/app-debug.apk')

. (Join-Path $PSScriptRoot 'android_env.ps1')
$b2bApkPath = (Resolve-Path -LiteralPath $Apk).Path
$b2bBuildTools = Join-Path $env:ANDROID_HOME 'build-tools/36.0.0'
$b2bBadging = & (Join-Path $b2bBuildTools 'aapt.exe') dump badging $b2bApkPath
if ($LASTEXITCODE -ne 0) { throw 'No se pudo leer el manifiesto del APK.' }
& (Join-Path $b2bBuildTools 'apksigner.bat') verify $b2bApkPath
if ($LASTEXITCODE -ne 0) { throw 'La firma del APK no es valida.' }

Add-Type -AssemblyName System.IO.Compression.FileSystem
$b2bArchive = [IO.Compression.ZipFile]::OpenRead($b2bApkPath)
try {
  $b2bEnvEntry = $b2bArchive.GetEntry('assets/flutter_assets/.env')
  if (-not $b2bEnvEntry) { throw 'Falta la configuracion publica del APK.' }
  $b2bReader = [IO.StreamReader]::new($b2bEnvEntry.Open())
  try { $b2bEnvText = $b2bReader.ReadToEnd() } finally { $b2bReader.Dispose() }
  $b2bSettings = @{}
  foreach ($b2bLine in ($b2bEnvText -split '\r?\n')) {
    if ($b2bLine -match '^\s*([A-Za-z_][A-Za-z0-9_]*)=(.*)$') {
      $b2bSettings[$Matches[1]] = $Matches[2].Trim()
    }
  }
  $b2bAllowedKeys = @(
    'NEXT_PUBLIC_SUPABASE_URL', 'NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY',
    'NEXT_PUBLIC_SUPABASE_PUBLISHABLE_DEFAULT_KEY', 'SUPABASE_AUTH_REDIRECT_URL',
    'NEXT_PUBLIC_WEB_PUSH_VAPID_PUBLIC_KEY', 'META_APP_ID', 'META_CLIENT_TOKEN'
  )
  if (@($b2bSettings.Keys | Where-Object { $_ -notin $b2bAllowedKeys }).Count) {
    throw 'El APK contiene variables fuera de la lista de configuracion publica.'
  }
  if ($b2bSettings.NEXT_PUBLIC_SUPABASE_URL -ne 'https://czswojzpekcsisudgfsg.supabase.co' -or
      $b2bSettings.SUPABASE_AUTH_REDIRECT_URL -ne 've.com.b2bconecta.app://auth-callback') {
    throw 'El APK no apunta al entorno de pruebas y retorno movil esperados.'
  }
  $b2bPublicKey = $b2bSettings.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_DEFAULT_KEY
  if (-not $b2bPublicKey) { $b2bPublicKey = $b2bSettings.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY }
  if ($b2bPublicKey -match '^eyJ') {
    $b2bPayload = $b2bPublicKey.Split('.')[1].Replace('-', '+').Replace('_', '/')
    $b2bPayload = $b2bPayload.PadRight($b2bPayload.Length + ((4 - $b2bPayload.Length % 4) % 4), '=')
    $b2bClaims = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b2bPayload)) | ConvertFrom-Json
    if ($b2bClaims.role -ne 'anon') { throw 'La clave empaquetada no es anonima/publica.' }
  } elseif ($b2bPublicKey -notmatch '^sb_publishable_') {
    throw 'Falta una clave publica valida en el APK.'
  }
  if (@($b2bArchive.Entries | Where-Object { $_.FullName -match '(qa|integrations)\.env|\.env\.local$' }).Count) {
    throw 'El APK contiene un archivo de configuracion privado.'
  }
  $b2bAbis = @($b2bArchive.Entries | ForEach-Object {
    if ($_.FullName -match '^lib/([^/]+)/libflutter\.so$') { $Matches[1] }
  } | Sort-Object -Unique)
  if (-not $b2bAbis.Count) { throw 'El APK no contiene el motor nativo de Flutter.' }
} finally { $b2bArchive.Dispose() }

$b2bReport = [ordered]@{
  checkedAt = (Get-Date).ToString('o')
  apk = $b2bApkPath
  bytes = (Get-Item -LiteralPath $b2bApkPath).Length
  sha256 = (Get-FileHash -LiteralPath $b2bApkPath -Algorithm SHA256).Hash
  package = ($b2bBadging | Where-Object { $_ -match '^package:' })
  minSdk = ($b2bBadging | Where-Object { $_ -match '^sdkVersion:' })
  targetSdk = ($b2bBadging | Where-Object { $_ -match '^targetSdkVersion:' })
  abis = $b2bAbis
  signatureVerified = $true
  sandboxProject = 'czswojzpekcsisudgfsg'
  mobileCallbackVerified = $true
  publicEnvironmentOnly = $true
  nativeRuntimeTest = 'pending'
}
$b2bReportPath = Join-Path $b2bRepoRoot 'build/local-audit/android-apk-verification.json'
New-Item -ItemType Directory -Path (Split-Path -Parent $b2bReportPath) -Force | Out-Null
$b2bReport | ConvertTo-Json | Set-Content -LiteralPath $b2bReportPath -Encoding UTF8
$b2bReport | ConvertTo-Json
