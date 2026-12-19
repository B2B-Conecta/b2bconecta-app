[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$settings = @{}
foreach ($name in @('sandbox.env', 'sandbox.env.local', 'qa.env.local')) {
  foreach ($line in [IO.File]::ReadAllLines((Join-Path $repoRoot "config\env\$name"))) {
    if ($line -match '^([A-Z_]+)=(.*)$') { $settings[$Matches[1]] = $Matches[2].Trim() }
  }
}
$baseUrl = $settings['NEXT_PUBLIC_SUPABASE_URL']
if ($baseUrl -ne 'https://czswojzpekcsisudgfsg.supabase.co' -or
    $settings['QA_SUPABASE_PROJECT_REF'] -ne 'czswojzpekcsisudgfsg') {
  throw 'Esta comprobacion solo admite el sandbox dedicado y sus cuentas ficticias.'
}
$key = $settings['NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY']
if ($key -notmatch '^sb_publishable_') { throw 'Falta la clave publica del sandbox.' }
$anonymousProducts = Invoke-RestMethod -Uri "$baseUrl/rest/v1/products?select=id&limit=1" -Headers @{ apikey = $key }
if (@($anonymousProducts).Count -ne 0) { throw 'El catalogo debe requerir una sesion.' }
$results = @()
foreach ($account in @(
  @{ Prefix = 'ALIADO'; Role = 'aliado' },
  @{ Prefix = 'IMPORTADOR'; Role = 'importador' },
  @{ Prefix = 'ADMIN'; Role = 'administrador' }
)) {
  $body = @{
    email = $settings["QA_$($account.Prefix)_EMAIL"]
    password = $settings["QA_$($account.Prefix)_PASSWORD"]
  } | ConvertTo-Json -Compress
  $session = $null
  try {
    $session = Invoke-RestMethod -Uri "$baseUrl/auth/v1/token?grant_type=password" -Method Post -ContentType 'application/json' -Headers @{ apikey = $key } -Body $body
    if (-not $session.access_token) { throw 'Auth no devolvio una sesion.' }
    $headers = @{ apikey = $key; Authorization = "Bearer $($session.access_token)" }
    $profile = Invoke-RestMethod -Uri "$baseUrl/rest/v1/profiles?id=eq.$($session.user.id)&select=id,role" -Headers $headers
    if (@($profile).Count -ne 1 -or $profile[0].role -ne $account.Role) { throw 'El rol no coincide con la cuenta de prueba.' }
    $products = Invoke-RestMethod -Uri "$baseUrl/rest/v1/products?select=id&limit=1000" -Headers $headers
    $orders = Invoke-RestMethod -Uri "$baseUrl/rest/v1/transaction_requests?select=id&limit=1000" -Headers $headers
    if (@($products).Count -eq 0) { throw 'El catalogo de prueba no es accesible.' }
    $results += [pscustomobject]@{ Role = $account.Role; Auth = 'OK'; OwnProfile = 'OK'; VisibleProducts = @($products).Count; VisibleOrders = @($orders).Count }
  } finally {
    if ($session.access_token) {
      Invoke-RestMethod -Uri "$baseUrl/auth/v1/logout?scope=local" -Method Post -Headers @{ apikey = $key; Authorization = "Bearer $($session.access_token)" } | Out-Null
    }
    $session = $null
    $body = $null
  }
}
$directory = Join-Path $repoRoot 'build\local-audit'
New-Item -ItemType Directory -Path $directory -Force | Out-Null
$results | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $directory 'sandbox-smoke.json') -Encoding UTF8
$results | Format-Table -AutoSize

# Probes without credentials or business writes. A rejection is expected for
# private integrations; the share preview is intentionally public.
$services = @()
foreach ($probe in @(
  @{ Name = 'map-coverage'; Method = 'Get'; Status = 401 },
  @{ Name = 'product-share-preview'; Method = 'Get'; Status = 200 },
  @{ Name = 'send-push-notification'; Method = 'Post'; Status = 401 },
  @{ Name = 'profit-stock-sync'; Method = 'Post'; Status = 401 }
)) {
  $arguments = @{
    Uri = "$baseUrl/functions/v1/$($probe.Name)"
    Method = $probe.Method
    UseBasicParsing = $true
  }
  if ($probe.Method -eq 'Post') { $arguments.ContentType = 'application/json'; $arguments.Body = '{}' }
  $response = $null
  try { $response = Invoke-WebRequest @arguments; $status = [int]$response.StatusCode }
  catch {
    if (-not $_.Exception.Response) { throw }
    $status = [int]$_.Exception.Response.StatusCode
  }
  if ($status -ne $probe.Status) { throw "Respuesta inesperada en $($probe.Name): $status" }
  $services += [pscustomobject]@{ Function = $probe.Name; Expected = $probe.Status; Actual = $status }
}
$services | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $directory 'sandbox-services-smoke.json') -Encoding UTF8
$services | Format-Table -AutoSize
