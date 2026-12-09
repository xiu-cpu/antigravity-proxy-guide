<#
.SYNOPSIS
  验收 FlClash 在 Windows（本机 / 笔记本）上的端口、TUN、Fake-IP、AI 策略组与 ChatGPT / Claude / Gemini 连通性。
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\verify-flclash-proxy.ps1
#>
param(
  [int]$Port = 7890
)

$ErrorActionPreference = 'Continue'
$proxy = "http://127.0.0.1:$Port"

Write-Host "=== 1. 本地代理端口与进程检查 ===" -ForegroundColor Cyan
$listeners = Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue |
  Where-Object { $_.LocalPort -in @($Port, 7890, 7897) } |
  Select-Object LocalAddress, LocalPort, @{N='Process';E={(Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue).ProcessName}}
if ($listeners) {
  $listeners | Format-Table -AutoSize
} else {
  Write-Host "[FAIL] 未检测到端口 $Port 监听，请确认 FlClash 已点击启动！" -ForegroundColor Red
}

$cvRunning = Get-Process -Name 'clash-verge', 'verge-mihomo' -ErrorAction SilentlyContinue
if ($cvRunning) {
  Write-Host "[WARN] 检测到 Clash Verge 仍在运行（$($cvRunning.ProcessName -join ', ')），建议退出 Clash Verge 防止双 TUN 冲突！" -ForegroundColor Yellow
}

Write-Host "=== 2. TUN 虚拟网卡与 Fake-IP 解析检查 ===" -ForegroundColor Cyan
$adapters = Get-NetAdapter -ErrorAction SilentlyContinue |
  Where-Object { $_.InterfaceDescription -match 'FlClash|Meta|Tun|Wintun|Clash|Mihomo' -or $_.Name -match 'FlClash|Meta|Clash' } |
  Select-Object Name, InterfaceDescription, Status
if ($adapters) {
  $adapters | Format-Table -AutoSize
} else {
  Write-Host "[WARN] 未检测到运行中的 TUN 网卡，请在 FlClash 网络/TUN 设置中确认已启用虚拟网卡。" -ForegroundColor Yellow
}

$dnsRes = Resolve-DnsName daily-cloudcode-pa.googleapis.com -ErrorAction SilentlyContinue | Select-Object Name, Type, IPAddress
if ($dnsRes) {
  $dnsRes | Format-Table -AutoSize
  $ips = $dnsRes | Where-Object { $_.IPAddress } | ForEach-Object { $_.IPAddress }
  if ($ips | Where-Object { $_ -like '198.18.*' }) {
    Write-Host "[PASS] Fake-IP 解析命中标准 198.18.x.x 网段" -ForegroundColor Green
  } elseif ($ips | Where-Object { $_ -like '28.0.*' }) {
    Write-Host "[FAIL] 命中机场非标 28.0.0.x 网段！请确认 DNS 覆写与 flclash-ai-stable.js 已生效。" -ForegroundColor Red
  } else {
    Write-Host "[INFO] 当前解析为真实 IP（可能未开启 TUN 或规则直连/DNS 未劫持）" -ForegroundColor Yellow
  }
}

Write-Host "=== 3. FlClash 运行快照 config.yaml 与策略组核验 ===" -ForegroundColor Cyan
$cfgPath = Join-Path $env:APPDATA 'com.follow\clash\config.yaml'
if (Test-Path -LiteralPath $cfgPath) {
  $py = @'
import yaml, sys
p = sys.argv[1]
with open(p, 'r', encoding='utf-8') as f:
    cfg = yaml.safe_load(f) or {}
dns = cfg.get('dns') or {}
tun = cfg.get('tun') or {}
print(f"ipv6={cfg.get('ipv6')} | find-process-mode={cfg.get('find-process-mode')} | mixed-port={cfg.get('mixed-port')}")
print(f"tun.enable={tun.get('enable')} | tun.stack={tun.get('stack')} | tun.mtu={tun.get('mtu')} | dns-hijack={tun.get('dns-hijack')}")
print(f"dns.ipv6={dns.get('ipv6')} | fake-ip-range={dns.get('fake-ip-range')} | use-hosts={dns.get('use-hosts')}")
print(f"nameserver={dns.get('nameserver')}")
for g in cfg.get('proxy-groups') or []:
    if g.get('name') in ('自动选择', 'ChatGPT', 'Claude', 'Gemini'):
        ps = g.get('proxies') or []
        print(f"Group {g['name']} ({g.get('type')}): count={len(ps)}, top3={ps[:3]}")
rules = [str(r) for r in (cfg.get('rules') or [])]
rejects = [r for r in rules[:10] if 'play.googleapis.com' in r and 'REJECT' in r]
print(f"Top Antigravity telemetry REJECT rules: {len(rejects)}/3")
'@
  $py | python - $cfgPath
} else {
  Write-Host "[WARN] 未找到 $cfgPath" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "=== 4. Antigravity settings.json 核验 ===" -ForegroundColor Cyan
$agSettings = Join-Path $env:APPDATA 'Antigravity\User\settings.json'
if (Test-Path -LiteralPath $agSettings) {
  $ag = Get-Content -LiteralPath $agSettings -Raw -Encoding UTF8 | ConvertFrom-Json
  Write-Host "http.proxy=$($ag.'http.proxy') | http.proxySupport=$($ag.'http.proxySupport')"
  if ($ag.'http.proxy' -eq $proxy -and $ag.'http.proxySupport' -eq 'on') {
    Write-Host "[PASS] Antigravity settings.json 配置匹配 $proxy" -ForegroundColor Green
  } else {
    Write-Host "[WARN] Antigravity settings.json 与 $proxy 不一致，请运行 apply-flclash-pc.ps1" -ForegroundColor Yellow
  }
} else {
  Write-Host "[INFO] 本机未找到 Antigravity settings.json（如未安装 Antigravity 可忽略）" -ForegroundColor DarkGray
}

Write-Host ""
Write-Host "=== 5. GPT / Claude / Gemini 实测连通性与 Google GeoIP 校验 ===" -ForegroundColor Cyan
Write-Host "[Google Terms 国家判定（连测 3 次，应为 Singapore / Japan / United States 等支持区）]"
1..3 | ForEach-Object {
  $html = (curl.exe -sS -L --max-time 10 -x $proxy -H "Accept-Language: en-US,en;q=0.9" "https://policies.google.com/terms?hl=en" 2>$null) -join "`n"
  if ($html) {
    $m = [regex]::Match($html, 'Country version:[^<]*(?:<[^>]+>[^<]*){0,3}')
    if ($m.Success) {
      $cv = ($m.Value -replace '<[^>]+>', ' ' -replace '\s+', ' ').Trim()
      Write-Host "  #$($_): $cv" -ForegroundColor Green
      return
    }
  }
  Write-Host "  #$($_): 获取失败或超时（请先确认 FlClash 已点击启动且监听端口 $Port）" -ForegroundColor Red
}

$checks = @(
  @{ Name = 'Google 204';          Url = 'https://www.gstatic.com/generate_204';          Hint = '预期 204' },
  @{ Name = 'Gemini AI Studio';    Url = 'https://aistudio.google.com/';                  Hint = '预期 200/302' },
  @{ Name = 'Antigravity CloudCode'; Url = 'https://daily-cloudcode-pa.googleapis.com/';  Hint = '预期 404（TLS已通）' },
  @{ Name = 'ChatGPT OpenAI API';  Url = 'https://api.openai.com/v1/models';              Hint = '预期 401（已到OpenAI）' },
  @{ Name = 'Claude Anthropic API'; Url = 'https://api.anthropic.com/v1/messages';        Hint = '预期 401/405（已到Anthropic）' }
)

foreach ($c in $checks) {
  $code = curl.exe -sS --max-time 10 -x $proxy -o NUL -w "%{http_code}" $c.Url 2>$null
  Write-Host ("  {0,-24} -> HTTP {1,-4} ({2})" -f $c.Name, $code, $c.Hint)
}
