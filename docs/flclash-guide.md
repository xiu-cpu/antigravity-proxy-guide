# FlClash 迁移与稳定配置指南（Antigravity + ChatGPT + Claude + Gemini）

> 适用环境：Windows 台式机 / 笔记本（FlClash v0.9.5+ / Mihomo 内核）与 Android 手机端。  
> 核心目标：替代 Clash Verge，用一套通用 JS 覆写脚本 + 一键配置脚本，解决机场订阅 IPv6 / 非标 `28.0.0.1/8` DNS 污染、空壳策略组与节点漂移，稳定直通 **Antigravity / Gemini / ChatGPT / Claude**，且支持换订阅无缝复用与双电脑一键同步。

---

## 一、脚本与工具清单

本仓库 [`scripts/`](../scripts) 目录提供开箱即用的 3 个脚本（均不写死任何机场或节点名）：

| 文件 | 适用平台 | 作用 |
|---|---|---|
| [`scripts/flclash-ai-stable.js`](../scripts/flclash-ai-stable.js) | Windows / macOS / Android 通用 | FlClash 通用 JS 覆写脚本：强制 `ipv6: false` 与 `dns.ipv6: false`、纠偏 `28.0.0.1/8 -> 198.18.0.1/16`、纯国内 DoH + Fake-IP 过滤；用通用地区/Emoji/协议正则剔除港澳俄中与流量伪节点，独立充实 `Gemini` / `ChatGPT` / `Claude` 策略组；将 `自动选择` 锁为手动 `select`；置顶 3 条 Antigravity 后台 `play.googleapis.com` 进程级 `REJECT`。 |
| [`scripts/apply-flclash-pc.ps1`](../scripts/apply-flclash-pc.ps1) | Windows（纯 PowerShell，自动备份） | 一键写入 FlClash 稳定基线（默认端口 `7890`、系统代理 + TUN 双开、MTU `1400`、`mips` + `cubic`、DNS 劫持、绕过私有路由、纯净 DoH 与 DNS 覆写白名单、`find-process-mode: strict`），并同步更新 Antigravity `settings.json` 与 `AntigravityLauncher\proxy-url.txt`。支持 `-Port` 自定义端口与 `-SkipFlClashAppConfig`。 |
| [`scripts/verify-flclash-proxy.ps1`](../scripts/verify-flclash-proxy.ps1) | Windows | 一键端到端验收：核查监听端口、TUN 网卡、`198.18.x.x` Fake-IP、`config.yaml` 关键项、Google 官方条款页 3 次真实出口国家判定，以及 OpenAI / Anthropic / Gemini / CloudCode 连通性。 |

---

## 二、Windows 一键配置与切换步骤（台式机 / 空白笔记本通用）

> 端口说明：默认统一使用 FlClash 原生端口 **`7890`**（与手机端、新装笔记本保持一致；如确需沿用 `7897`，执行脚本时加 `-Port 7897` 即可）。**注意**：同一台电脑不要同时开启 Clash Verge 和 FlClash 的 TUN/系统代理，避免虚拟网卡路由冲突。

### 第 1 步：安装 FlClash 并导入订阅，随后彻底退出

1. 安装 FlClash（v0.9.5+），在左侧 **配置** 导入你的订阅链接，确认节点列表拉取成功。
2. **右键右下角托盘里的 FlClash 图标 -> 退出**（必须先退出，否则运行中的 FlClash 会在退出时把旧内存配置覆盖回磁盘）。

### 第 2 步：运行一键配置脚本

在仓库根目录打开 PowerShell 执行：

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\apply-flclash-pc.ps1
```

脚本会自动时间戳备份原 `shared_preferences.json` 与 Antigravity `settings.json`，写入完整稳定参数并把 Antigravity 对齐到 `http://127.0.0.1:7890`。

> 如果你之前给 Git 全局配过旧代理端口（如 `7897`），顺手同步一下避免 `git push/pull` 连不上 GitHub：
> ```powershell
> git config --global http.https://github.com/.proxy http://127.0.0.1:7890
> git config --global https.https://github.com/.proxy http://127.0.0.1:7890
> ```

### 第 3 步：停用并退出旧代理（若本机原装有 Clash Verge）

在 Clash Verge 关闭「开机自启」、「虚拟网卡模式」和「系统代理」，然后托盘右键完全退出。空白笔记本直接跳过此步。

### 第 4 步：在 FlClash 中导入并绑定覆写脚本（v0.9.5 界面路径）

FlClash v0.9.5 分两步挂载脚本：

1. **新建/导入脚本**：点左侧 **`工具 -> 进阶配置 -> </> 脚本`**，点 `+` 新建或导入 [`scripts/flclash-ai-stable.js`](../scripts/flclash-ai-stable.js) 并保存（例如命名为 `flclash-ai-stable`）。

![工具 -> 进阶配置 -> 脚本入口](../images/flclash-script-menu.png)

2. **绑定到订阅**：点左侧 **`配置`** -> 点订阅卡片上的 **`⋮ -> 扩展 -> 扩展脚本`**，选中刚刚保存的 `flclash-ai-stable`。下方 **「附加规则」保持为空即可**（所有 AI 与遥测规则都已包含在脚本内）。

![配置 -> 扩展 -> 绑定扩展脚本，附加规则留空](../images/flclash-extend-script.png)

### 第 5 步：启动代理、确认策略组并一键验收

1. 回到 **仪表盘** 点击启动按钮（首次开启 TUN 若提示安装 `FlClashHelperService`，点击允许）。
2. 点左侧 **代理**，确认 `Gemini`、`ChatGPT`、`Claude` 三个组均已选中低延迟支持区节点（脚本会自动把新/日/美高速节点排在首位；你也可随时手动点选其他支持区节点，FlClash 会永久记住）。
3. 重启 Antigravity，执行验收脚本：

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\verify-flclash-proxy.ps1
```

实测全部通过时的标准输出与面板状态：

```text
=== 1. 本地代理端口与进程检查 ===
127.0.0.1         7890 FlClashCore

=== 2. TUN 虚拟网卡与 Fake-IP 解析检查 ===
FlClash Meta Tunnel          Up
daily-cloudcode-pa.googleapis.com    A 198.18.0.7
[PASS] Fake-IP 解析命中标准 198.18.x.x 网段

=== 3. FlClash 运行快照 config.yaml 与策略组核验 ===
ipv6=False | find-process-mode=strict | mixed-port=7890
tun.enable=True | tun.stack=mips | tun.mtu=1400 | dns-hijack=['any:53', 'tcp://any:53']
dns.ipv6=False | fake-ip-range=198.18.0.1/16 | use-hosts=False
Top Antigravity telemetry REJECT rules: 3/3

=== 5. GPT / Claude / Gemini 实测连通性与 Google GeoIP 校验 ===
  #1: Country version: Singapore
  #2: Country version: Singapore
  #3: Country version: Singapore
  Google 204               -> HTTP 204  (预期 204)
  Gemini AI Studio         -> HTTP 302  (预期 200/302)
  Antigravity CloudCode    -> HTTP 404  (预期 404（TLS已通）)
  ChatGPT OpenAI API       -> HTTP 401  (预期 401（已到OpenAI）)
  Claude Anthropic API     -> HTTP 405  (预期 401/405（已到Anthropic）)
```

![FlClash 仪表盘与服务状态全绿实测](../images/flclash-dashboard-verified.png)

---

## 三、双电脑同步与手机端复用

### 1. 台式机 <-> 笔记本一键克隆

- 在已验好的电脑上打开 FlClash **`工具 -> 备份与恢复`**，导出本地 `backup.zip`（或配置坚果云等 WebDAV 长期同步）。
- 另一台电脑安装 FlClash 后在同一位置点「恢复」，订阅、脚本与网络/DNS/TUN 参数一次 1:1 还原。
- 若另一台电脑也装了 Antigravity，仅同步 IDE 代理端口即可：

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\apply-flclash-pc.ps1 -SkipFlClashAppConfig
powershell -ExecutionPolicy Bypass -File .\scripts\verify-flclash-proxy.ps1
```

### 2. Android 手机端复用（重要避坑）

- **只导入 [`scripts/flclash-ai-stable.js`](../scripts/flclash-ai-stable.js) 这一个脚本文件**（路径同样是 `工具 -> 进阶配置 -> </> 脚本` + `配置 -> 扩展 -> 扩展脚本`）。
- 3 条 Antigravity 遥测拦截规则绑定了 Windows `.exe` 进程名，在 Android 上不会误伤 Google Play 商店。
- **切勿把电脑导出的 `backup.zip` 全量恢复到手机**：电脑开了「系统代理」，手机端应保持纯 VPN（关闭系统代理）并保留自己的「访问控制」应用黑名单。

---

## 四、后续换新订阅 & 常见问题

- **流量用完换新机场订阅**：`flclash-ai-stable.js` 使用通用地区/Emoji/城市名/协议正则，不写死任何节点名；应用级设置全局保留，无需重跑 `apply-flclash-pc.ps1`。导入新订阅后只需一步：**新订阅卡片 `⋮ -> 扩展 -> 扩展脚本` -> 选中已有的 `flclash-ai-stable`**。
- **笔记本切 Wi-Fi / 手机热点偶发卡死**：在 FlClash 网络/TUN 设置将栈模式从 `mips` 改为 `mixed`，确认「自动关闭连接」已开启。
- **某个 AI 平台检测失败或遇风控**：说明该组当前选中的单个节点本身失效或被风控，直接在 FlClash「代理」页对应组内换同组另一个支持区节点并关闭旧连接即可。
- **VirtualBox / 华为 eNSP 共存**：脚本已默认开启 `bypassPrivateRoute`（绕过私有路由），不会劫持 `192.168.56.x` 等局域网段。
- **Antigravity 日志每 5 秒出现 `play.googleapis.com: EOF`**：属于进程级遥测拦截生效的正常现象，不是断流故障。
