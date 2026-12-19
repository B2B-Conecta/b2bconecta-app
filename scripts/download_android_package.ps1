[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$MetadataFile,
  [Parameter(Mandatory)][string]$DestinationFile
)
$ErrorActionPreference = 'Stop'
$b2bRoot = Split-Path -Parent $PSScriptRoot
$b2bAllowed = [IO.Path]::GetFullPath((Join-Path $b2bRoot '.local-tools\android')) + [IO.Path]::DirectorySeparatorChar
$b2bDestination = [IO.Path]::GetFullPath((Join-Path $b2bRoot $DestinationFile))
if (-not $b2bDestination.StartsWith($b2bAllowed, [StringComparison]::OrdinalIgnoreCase)) {
  throw 'El destino debe estar dentro de .local-tools/android.'
}
$b2bPackage = Get-Content -LiteralPath $MetadataFile -Raw | ConvertFrom-Json
if (-not $b2bPackage.url.StartsWith('https://dl.google.com/android/repository/')) {
  throw 'Solo se admiten paquetes del repositorio oficial de Android.'
}
$b2bAlgorithm = switch ($b2bPackage.checksumType) {
  'sha1' { 'SHA1' }
  'sha-256' { 'SHA256' }
  default { throw 'Algoritmo de integridad no admitido.' }
}
if ((Test-Path -LiteralPath $b2bDestination) -and
    (Get-Item -LiteralPath $b2bDestination).Length -eq $b2bPackage.size -and
    (Get-FileHash -LiteralPath $b2bDestination -Algorithm $b2bAlgorithm).Hash -eq $b2bPackage.checksum) {
  Write-Output 'Paquete completo ya verificado.'
  exit 0
}
$b2bPartsDirectory = $b2bDestination + '.parts'
New-Item -ItemType Directory -Path $b2bPartsDirectory -Force | Out-Null
$b2bChunkSize = 32MB
$b2bCount = [int][math]::Ceiling($b2bPackage.size / $b2bChunkSize)
$b2bParts = @(0..($b2bCount - 1) | ForEach-Object -Parallel {
  $ErrorActionPreference = 'Stop'
  $package = $using:b2bPackage
  $chunk = $using:b2bChunkSize
  $directory = $using:b2bPartsDirectory
  $start = [long]$_ * $chunk
  $end = [long][math]::Min($start + $chunk - 1, $package.size - 1)
  $expectedSize = $end - $start + 1
  $part = Join-Path $directory ('{0:D3}.part' -f $_)
  $headers = $part + '.headers'
  $expectedRange = 'Content-Range: bytes ' + $start + '-' + $end + '/' + $package.size
  $valid = (Test-Path -LiteralPath $part) -and (Test-Path -LiteralPath $headers) -and
    (Get-Item -LiteralPath $part).Length -eq $expectedSize -and
    [IO.File]::ReadAllText($headers).Contains($expectedRange, [StringComparison]::OrdinalIgnoreCase)
  if (-not $valid) {
    & curl.exe --fail --location --silent --show-error --retry 2 --connect-timeout 20 --max-time 240 --max-filesize $expectedSize --range "$start-$end" --dump-header $headers $package.url --output $part
    if ($LASTEXITCODE -ne 0) { throw "Fallo en fragmento $_" }
    if ((Get-Item -LiteralPath $part).Length -ne $expectedSize -or
        -not [IO.File]::ReadAllText($headers).Contains($expectedRange, [StringComparison]::OrdinalIgnoreCase)) {
      throw "Rango de descarga inesperado en fragmento $_"
    }
  }
  [pscustomobject]@{ Index = $_; Path = $part }
} -ThrottleLimit 4)
if ($b2bParts.Count -ne $b2bCount) { throw 'Descarga incompleta; se puede volver a ejecutar para reanudar.' }
$b2bOutput = [IO.File]::Create($b2bDestination)
try {
  foreach ($part in ($b2bParts | Sort-Object Index)) {
    $inputStream = [IO.File]::OpenRead($part.Path)
    try { $inputStream.CopyTo($b2bOutput, 1MB) } finally { $inputStream.Dispose() }
  }
} finally { $b2bOutput.Dispose() }
if ((Get-FileHash -LiteralPath $b2bDestination -Algorithm $b2bAlgorithm).Hash -ne $b2bPackage.checksum) {
  throw 'La integridad del paquete no coincide con el repositorio oficial.'
}
[pscustomobject]@{ File = $b2bDestination; Bytes = $b2bPackage.size; Checksum = $b2bPackage.checksum; Verified = $true } |
  ConvertTo-Json | Set-Content -LiteralPath ($b2bDestination + '.verified.json') -Encoding UTF8
Write-Output "Paquete oficial verificado: $b2bDestination"
