<#
.SYNOPSIS
  一键配置 Windows 本机 / 笔记本的 FlClash 基线参数与 Antigravity 代理端口（默认 7890）。
.DESCRIPTION
  1. 在 FlClash 完全退出后，备份并写入 %APPDATA%\com.follow\clash\shared_preferences.json 的关键稳定项：
     - 端口 7890、规则模式、禁用 IPv6、find-process-mode: strict
     - TUN 虚拟网卡开启、MTU 1400、stack: mips、cubic、DNS 劫持开启、绕过私有路由（不干扰 VirtualBox/eNSP）
     - 系统代理开启、关闭追加系统 DNS、自动关闭连接开启、延迟测试超时 5000ms
     - 纯净 DoH（doh.pub + dns.alidns.com）+ 标准 Fake-IP (198.18.0.1/16) + Fake-IP 过滤清单 + 覆写白名单键
  2. 同步更新 Antigravity settings.json (http.proxy + http.proxySupport=on) 与 AntigravityLauncher\proxy-url.txt（若存在）。
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\apply-flclash-pc.ps1
  powershell -ExecutionPolicy Bypass -File .\apply-flclash-pc.ps1 -SkipFlClashAppConfig
#>
param(
  [int]$Port = 7890,
  [switch]$SkipFlClashAppConfig,
  [switch]$SkipAntigravity,
  [switch]$Force
)

$ErrorActionPreference = 'Stop'
$proxyUrl = "http://127.0.0.1:$Port"
$ts = Get-Date -Format 'yyyyMMdd-HHmmss'

Write-Host "=== FlClash PC / 笔记本一键配置 (目标端口: $Port) ===" -ForegroundColor Cyan

# --- 1. 配置 FlClash shared_preferences.json ---
if (-not $SkipFlClashAppConfig) {
  $running = Get-Process -Name 'FlClash', 'FlClashCore' -ErrorAction SilentlyContinue
  if ($running -and -not $Force) {
    Write-Host "[STOP] 检测到 FlClash 正在运行！" -ForegroundColor Red
    Write-Host "请先在右下角托盘右键彻底「退出」FlClash，然后再重新运行本脚本（否则 FlClash 退出时会覆盖配置）。" -ForegroundColor Yellow
    Write-Host "（如果仅想配置 Antigravity 代理端口，可加参数 -SkipFlClashAppConfig）" -ForegroundColor DarkGray
    exit 1
  }

  $flDir = Join-Path $env:APPDATA 'com.follow\clash'
  $spPath = Join-Path $flDir 'shared_preferences.json'

  if (-not (Test-Path -LiteralPath $spPath)) {
    Write-Host "[WARN] 未找到 $spPath 。请先安装并打开一次 FlClash，导入订阅后再退出并运行本脚本。" -ForegroundColor Yellow
  } else {
    $bakPath = "$spPath.bak-$ts"
    Copy-Item -LiteralPath $spPath -Destination $bakPath -Force
    Write-Host "[OK] 已备份原 FlClash 配置: $bakPath" -ForegroundColor Green

    $rawJson = Get-Content -LiteralPath $spPath -Raw -Encoding UTF8
    $outer = $rawJson | ConvertFrom-Json
    $cfg = $outer.'flutter.config' | ConvertFrom-Json

    # 1.1 应用设置
    $cfg.appSettingProps.closeConnections = $true
    $cfg.appSettingProps.delayTestTimeout = 5000
    $cfg.appSettingProps.checkCertificate = $true
    $cfg.appSettingProps.autoLaunch = $true
    $cfg.appSettingProps.autoRun = $true
    if (-not $cfg.appSettingProps.userAgents -or $cfg.appSettingProps.userAgents.Count -eq 0) {
      $cfg.appSettingProps.userAgents = @('clash-verge/v2.4.2', 'ClashforWindows/0.19.23')
    }

    # 1.2 网络与 VPN / TUN 开关（Windows 推荐系统代理 + TUN 双开，兼顾浏览器/CLI/Antigravity）
    $cfg.networkProps.systemProxy = $true
    $cfg.networkProps.bypassPrivateRoute = $true
    $cfg.networkProps.appendSystemDns = $false

    $cfg.vpnProps.enable = $true
    $cfg.vpnProps.systemProxy = $true
    $cfg.vpnProps.ipv6 = $false
    $cfg.vpnProps.dnsHijacking = $true

    # 1.3 核心覆写参数（patchClashConfig）
    $pcc = $cfg.patchClashConfig
    $pcc.'mixed-port' = $Port
    $pcc.mode = 'rule'
    $pcc.ipv6 = $false
    $pcc.'find-process-mode' = 'strict'
    $pcc.'unified-delay' = $true
    $pcc.'tcp-concurrent' = $true
    $pcc.'general-override-keys' = @(
      'ipv6',
      'find-process-mode',
      'unified-delay',
      'tcp-concurrent'
    )

    # TUN 参数（MTU 1400 防断流 + mips/cubic + DNS 劫持）
    $pcc.tun.enable = $true
    $pcc.tun.device = 'FlClash'
    $pcc.tun.stack = 'mips'
    $pcc.tun.mtu = 1400
    $pcc.tun.'congestion-controller' = 'cubic'

    $pcc.'tun-override'.mtu = 1400
    $pcc.'tun-override'.'congestion-controller' = 'cubic'
    $pcc.'tun-override'.'strict-route' = $false
    $pcc.'tun-override'.'dns-hijack' = @('any:53', 'tcp://any:53')
    $pcc.'tun-override-keys' = @(
      'mtu',
      'congestion-controller',
      'dns-hijack'
    )

    # DNS 覆写（融合手机 FlClash 纯净 DoH 与 Antigravity 防送中 198.18.0.1/16 基线）
    $doh = @('https://doh.pub/dns-query', 'https://dns.alidns.com/dns-query')
    $pcc.dns.enable = $true
    $pcc.dns.listen = ''
    $pcc.dns.'prefer-h3' = $false
    $pcc.dns.'use-hosts' = $false
    $pcc.dns.'use-system-hosts' = $false
    $pcc.dns.'respect-rules' = $false
    $pcc.dns.ipv6 = $false
    $pcc.dns.'enhanced-mode' = 'fake-ip'
    $pcc.dns.'fake-ip-range' = '198.18.0.1/16'
    $pcc.dns.'fake-ip-filter-mode' = 'blacklist'
    $pcc.dns.'default-nameserver' = @('114.114.114.114', '223.5.5.5', '119.29.29.29')
    $pcc.dns.nameserver = $doh
    $pcc.dns.'proxy-server-nameserver' = $doh
    $pcc.dns.'direct-nameserver' = $doh
    $pcc.dns.fallback = @()
    $pcc.dns.'fake-ip-filter' = @(
      '*.lan',
      '*.local',
      '*.localhost',
      '*.localdomain',
      '*.home.arpa',
      '+.msftconnecttest.com',
      '+.msftncsi.com',
      'dns.msftncsi.com',
      'www.msftncsi.com',
      'www.msftconnecttest.com',
      'time.*.com',
      'time.*.gov',
      'time.*.edu.cn',
      'time.*.apple.com',
      'ntp.*.com',
      '+.pool.ntp.org',
      '+.market.xiaomi.com',
      '+.heytapmobi.com',
      '+.vivo.com.cn',
      '+.vivo.com'
    )
    $pcc.dns.'fallback-filter'.geoip = $true
    $pcc.dns.'fallback-filter'.'geoip-code' = 'CN'
    $pcc.dns.'fallback-filter'.geosite = @()
    $pcc.dns.'fallback-filter'.ipcidr = @('240.0.0.0/4', '0.0.0.0/32')
    $pcc.dns.'fallback-filter'.domain = @('+.google.com', '+.facebook.com', '+.youtube.com')

    $pcc.'dns-override-keys' = @(
      'enable',
      'ipv6',
      'prefer-h3',
      'use-hosts',
      'use-system-hosts',
      'respect-rules',
      'enhanced-mode',
      'fake-ip-range',
      'fake-ip-filter-mode',
      'fake-ip-filter',
      'default-nameserver',
      'nameserver',
      'proxy-server-nameserver',
      'direct-nameserver',
      'fallback',
      'fallback-filter'
    )

    $outer.'flutter.config' = ($cfg | ConvertTo-Json -Depth 20 -Compress)
    $outJson = ($outer | ConvertTo-Json -Depth 5 -Compress)
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($spPath, $outJson, $utf8NoBom)
    Write-Host "[OK] 已写入 FlClash 稳定配置: $spPath" -ForegroundColor Green
  }
}

# --- 2. 配置 Antigravity settings.json 与 AntigravityLauncher ---
if (-not $SkipAntigravity) {
  $agUserDir = Join-Path $env:APPDATA 'Antigravity\User'
  $agSettings = Join-Path $agUserDir 'settings.json'

  if (-not (Test-Path -LiteralPath $agUserDir)) {
    New-Item -ItemType Directory -Path $agUserDir -Force | Out-Null
  }

  $data = @{}
  if (Test-Path -LiteralPath $agSettings) {
    $bakAg = "$agSettings.proxy-backup-$ts"
    Copy-Item -LiteralPath $agSettings -Destination $bakAg -Force
    Write-Host "[OK] 已备份 Antigravity settings.json: $bakAg" -ForegroundColor Green
    $raw = Get-Content -LiteralPath $agSettings -Raw -Encoding UTF8
    if ($raw -and $raw.Trim().Length -gt 0) {
      # 兼容标准 JSON 对象
      $parsed = $raw | ConvertFrom-Json
      foreach ($prop in $parsed.PSObject.Properties) {
        $data[$prop.Name] = $prop.Value
      }
    }
  }

  $data['http.proxy'] = $proxyUrl
  $data['http.proxySupport'] = 'on'

  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  $formatted = ($data | ConvertTo-Json -Depth 10) + "`n"
  [System.IO.File]::WriteAllText($agSettings, $formatted, $utf8NoBom)
  Write-Host "[OK] 已更新 Antigravity 代理设置: $agSettings -> $proxyUrl (proxySupport=on)" -ForegroundColor Green

  $launcherProxyFile = Join-Path $env:LOCALAPPDATA 'AntigravityLauncher\proxy-url.txt'
  if (Test-Path -LiteralPath $launcherProxyFile) {
    Copy-Item -LiteralPath $launcherProxyFile -Destination "$launcherProxyFile.bak-$ts" -Force
    [System.IO.File]::WriteAllText($launcherProxyFile, "$proxyUrl`r`n", $utf8NoBom)
    Write-Host "[OK] 已更新 AntigravityLauncher 端口记录: $launcherProxyFile -> $proxyUrl" -ForegroundColor Green
  }
}

Write-Host ""
Write-Host "下一步：" -ForegroundColor Cyan
Write-Host "1. 打开 FlClash -> 「工具 -> 进阶配置 -> 脚本」新建/导入同目录的 flclash-ai-stable.js 并保存。"
Write-Host "2. 进入「配置 -> 订阅卡片 ⋮ -> 扩展 -> 扩展脚本」选中 flclash-ai-stable（下方「附加规则」保持为空即可）。"
Write-Host "3. 若本机曾装过 Clash Verge，先关闭其开机自启并完全退出（避免双 TUN 冲突），再在 FlClash 仪表盘点击启动（首次开 TUN 若提示安装 Helper Service 点允许）。"
Write-Host "4. 在 FlClash「代理」页确认 Gemini / ChatGPT / Claude 三个策略组均已选定低延迟支持区节点。"
Write-Host "5. 重启 Antigravity（如有安装），然后运行 .\verify-flclash-proxy.ps1 做端到端验收。"
