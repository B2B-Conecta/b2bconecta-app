[CmdletBinding()]
param(
  [ValidateSet('doctor', 'build', 'emulator', 'run')]
  [string]$Action = 'doctor',
  [string]$Device = 'emulator-5554',
  [ValidateSet('android-x64', 'android-arm64', 'android-arm,android-arm64,android-x64')]
  [string]$TargetPlatform = 'android-x64'
)

. (Join-Path $PSScriptRoot 'android_env.ps1')
Set-Location -LiteralPath $b2bRepoRoot
$b2bFlutterCommand = Join-Path $b2bFlutter 'bin\flutter.bat'

if ($Action -eq 'doctor') {
  & $b2bFlutterCommand doctor -v
  & adb.exe devices -l
  & emulator.exe -accel-check
  exit $LASTEXITCODE
}

if ($Action -eq 'emulator') {
  & emulator.exe -accel-check
  if ($LASTEXITCODE -ne 0) {
    throw 'Falta aceleracion de Windows. Ver docs/ANDROID_QA_WINDOWS.md.'
  }
  & emulator.exe -avd 'B2B_Sandbox_API_36' -memory 1536 -cores 2 -gpu swiftshader -no-snapshot -no-boot-anim
  exit $LASTEXITCODE
}

if ($Action -eq 'run') {
  if ($Device -notmatch '^emulator-\d+$') {
    throw 'Este comando de QA ejecuta solo en emuladores. Para telefono, use el APK y un procedimiento de instalacion explicito.'
  }
}

# Keep a recoverable copy outside build/: an interrupted process cannot run
# finally. The next build recovers it before changing the public environment.
$b2bEnvBackup = Join-Path $b2bToolRoot 'qa-environment-backup.json'
$b2bEnvLock = [IO.File]::Open(
  (Join-Path $b2bToolRoot 'qa-environment.lock'),
  [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None
)
$b2bEnvFile = Join-Path $b2bRepoRoot '.env'
$b2bExitCode = 1
try {
  if (Test-Path -LiteralPath $b2bEnvBackup) {
    $b2bRecovery = [IO.File]::ReadAllText($b2bEnvBackup) | ConvertFrom-Json
    if ($b2bRecovery.Existed) {
      [IO.File]::WriteAllBytes($b2bEnvFile, [Convert]::FromBase64String($b2bRecovery.Content))
    } elseif (Test-Path -LiteralPath $b2bEnvFile) {
      Remove-Item -LiteralPath $b2bEnvFile
    }
    Remove-Item -LiteralPath $b2bEnvBackup
    Write-Host 'Configuracion anterior recuperada tras una interrupcion.'
  }
  $b2bEnvExisted = Test-Path -LiteralPath $b2bEnvFile
  $b2bPreviousEnv = if ($b2bEnvExisted) { [IO.File]::ReadAllBytes($b2bEnvFile) } else { $null }
  $b2bBackupJson = @{
    Existed = $b2bEnvExisted
    Content = if ($b2bEnvExisted) { [Convert]::ToBase64String($b2bPreviousEnv) } else { '' }
  } | ConvertTo-Json
  [IO.File]::WriteAllText($b2bEnvBackup, $b2bBackupJson, [Text.UTF8Encoding]::new($false))
  try {
    & (Join-Path $PSScriptRoot 'local_qa.ps1') -Action prepare -Environment sandbox -FlutterSdk $b2bFlutter -Port 3001
    if ($LASTEXITCODE -ne 0) { throw 'No se pudieron preparar las dependencias bloqueadas.' }
    $b2bEnvLines = [IO.File]::ReadAllLines($b2bEnvFile) | ForEach-Object {
      if ($_ -match '^SUPABASE_AUTH_REDIRECT_URL=') {
        'SUPABASE_AUTH_REDIRECT_URL=ve.com.b2bconecta.app://auth-callback'
      } else { $_ }
    }
    [IO.File]::WriteAllLines($b2bEnvFile, $b2bEnvLines, [Text.UTF8Encoding]::new($false))
    Write-Host 'Android QA: Supabase sandbox czswojzpekcsisudgfsg; retorno movil.'
    $b2bLogArguments = @()
    if ($VerbosePreference -eq 'Continue') { $b2bLogArguments += '--verbose' }
    if ($Action -eq 'build') {
      & $b2bFlutterCommand build apk --debug --no-pub "--target-platform=$TargetPlatform" @b2bLogArguments
    } else {
      & $b2bFlutterCommand run -d $Device --no-pub @b2bLogArguments
    }
    $b2bExitCode = $LASTEXITCODE
  } finally {
    if ($b2bEnvExisted) {
      [IO.File]::WriteAllBytes($b2bEnvFile, $b2bPreviousEnv)
    } elseif (Test-Path -LiteralPath $b2bEnvFile) {
      Remove-Item -LiteralPath $b2bEnvFile
    }
    Remove-Item -LiteralPath $b2bEnvBackup
  }
} finally {
  $b2bEnvLock.Dispose()
}
exit $b2bExitCode
