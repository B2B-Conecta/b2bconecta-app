$ErrorActionPreference = 'Stop'
$previewNode = (Get-Command node).Source
$ruleName = 'B2B-Conecta-Sandbox-LAN-3001'
try {
  if (-not (Get-NetFirewallRule -Name $ruleName -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -Name $ruleName -DisplayName 'B2B Conecta pruebas desde Wi-Fi' -Direction Inbound -Action Allow -Protocol TCP -LocalPort 3001 -LocalAddress 192.168.0.106 -RemoteAddress LocalSubnet -Profile Private -Program $previewNode -ErrorAction Stop | Out-Null
  }
  'Firewall LAN configurado' | Set-Content -LiteralPath 'E:\B2B-Conecta-App\build\local-audit\lan-firewall-status.txt'
} catch {
  $_.Exception.Message | Set-Content -LiteralPath 'E:\B2B-Conecta-App\build\local-audit\lan-firewall-status.txt'
  exit 1
}
