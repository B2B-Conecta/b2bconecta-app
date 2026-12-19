[CmdletBinding()]
param(
  [ValidateSet('prepare', 'verify', 'serve')]
  [string]$Action = 'serve',
  [ValidateSet('local', 'staging', 'sandbox')]
  [string]$Environment = 'sandbox',
  [string]$FlutterSdk = $env:B2B_FLUTTER_SDK,
  [ValidateRange(1024, 65535)]
  [int]$Port = 3000
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $repoRoot

if ($FlutterSdk) {
  $flutterCommand = Join-Path $FlutterSdk 'bin\flutter.bat'
  if (-not (Test-Path -LiteralPath $flutterCommand -PathType Leaf)) {
    throw 'No se encontro Flutter en la carpeta indicada con -FlutterSdk.'
  }
} else {
  $flutterCommand = (Get-Command flutter -ErrorAction Stop).Source
}

# Solo configuracion publica del cliente. Las credenciales QA nunca se copian.
$template = Join-Path $repoRoot "config\env\$Environment.env"
$override = Join-Path $repoRoot "config\env\$Environment.env.local"
$publicKeys = @(
  'NEXT_PUBLIC_SUPABASE_URL',
  'NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY',
  'NEXT_PUBLIC_SUPABASE_PUBLISHABLE_DEFAULT_KEY',
  'SUPABASE_AUTH_REDIRECT_URL',
  'NEXT_PUBLIC_WEB_PUSH_VAPID_PUBLIC_KEY',
  'META_APP_ID',
  'META_CLIENT_TOKEN'
)
$settings = [ordered]@{}
foreach ($inputFile in @($template, $override)) {
  if (-not (Test-Path -LiteralPath $inputFile)) { continue }
  foreach ($line in [IO.File]::ReadAllLines($inputFile)) {
    if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)=(.*)$' -and $Matches[1] -in $publicKeys) {
      $settings[$Matches[1]] = $Matches[2].Trim()
    }
  }
}
$expectedUrl = if ($Environment -eq 'staging') {
  'https://kdrccmqcrruixuworlmz.supabase.co'
} elseif ($Environment -eq 'sandbox') {
  'https://czswojzpekcsisudgfsg.supabase.co'
} else { 'http://127.0.0.1:54321' }
if ($settings['NEXT_PUBLIC_SUPABASE_URL'] -ne $expectedUrl) {
  throw 'La URL no coincide con el entorno de pruebas seleccionado.'
}
$key = $settings['NEXT_PUBLIC_SUPABASE_PUBLISHABLE_DEFAULT_KEY']
if (-not $key) { $key = $settings['NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY'] }
if (-not $key -or $key -match 'YOUR_|REPLACE_ME|your_publishable_key|^sb_secret_') {
  throw "Configure una clave publica valida en config/env/$Environment.env.local."
}
if ($key -match '^eyJ') {
  try {
    $payload = $key.Split('.')[1].Replace('-', '+').Replace('_', '/')
    $payload = $payload.PadRight($payload.Length + ((4 - $payload.Length % 4) % 4), '=')
    $claims = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($payload)) | ConvertFrom-Json
  } catch { throw 'La clave JWT de configuracion no es valida.' }
  if ($claims.role -ne 'anon') { throw 'El cliente de pruebas solo admite una clave anon/publica.' }
} elseif ($key -notmatch '^sb_publishable_') {
  throw 'Se esperaba una clave publica de Supabase.'
}
$settings['SUPABASE_AUTH_REDIRECT_URL'] = "http://localhost:$Port"
$envLines = @('# Configuracion publica para pruebas locales; no incluye credenciales QA.')
foreach ($entry in $settings.GetEnumerator()) { $envLines += "$($entry.Key)=$($entry.Value)" }
[IO.File]::WriteAllLines((Join-Path $repoRoot '.env'), $envLines, [Text.UTF8Encoding]::new($false))
Write-Host "Entorno: $Environment; navegador: http://localhost:$Port"

if ($Action -eq 'prepare') {
  & $flutterCommand pub get --enforce-lockfile
  exit $LASTEXITCODE
}
if ($Action -eq 'serve') {
  & $flutterCommand run -d web-server --web-hostname=127.0.0.1 "--web-port=$Port" --no-pub --dart-define=BROWSER_IMAGE_DECODING_ENABLED=false
  exit $LASTEXITCODE
}

$outputDirectory = Join-Path $repoRoot 'build\local-audit'
New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
$steps = @(
  @{ Name = 'analyze'; Arguments = @('analyze', '--no-pub', '--no-fatal-infos') },
  @{ Name = 'tests'; Arguments = @('test', '--no-pub', '--reporter', 'expanded') },
  @{ Name = 'build-web'; Arguments = @('build', 'web', '--release', '--no-pub') }
)
$results = @()
foreach ($step in $steps) {
  $stepArguments = $step.Arguments
  & $flutterCommand @stepArguments 2>&1 | Tee-Object -FilePath (Join-Path $outputDirectory "$($step.Name).txt")
  $results += [pscustomobject]@{ Step = $step.Name; ExitCode = $LASTEXITCODE }
}
$results | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $outputDirectory 'results.json') -Encoding UTF8
$results | Format-Table -AutoSize
if (@($results | Where-Object ExitCode -ne 0).Count -gt 0) { exit 1 }
exit 0
