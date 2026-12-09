# Antigravity 代理接入 SKILL（完整版）

> 适用场景：Antigravity（Google 的 VSCode fork AI IDE）及其任何 VSCode 内核 fork 应用**无法连接 googleapis.com / Code Assist**，报 `dial tcp ... timeout`、`403 LOCATION_NOT_ELIGIBLE`、`400 User location is not supported` 等错误；或任何"系统代理开着但某应用还是连不上外网"的情况。
> 目标：系统代理 / Clash 配置**一行都不动**，让这一个应用自己走代理；并完成订阅额度闭环。

---

## 一、核心原理（先懂再动手，30 秒版）

1. **VSCode 内核（Electron/Node 网络栈）不理会系统代理**——部分网络组件直接 `dial tcp 目标IP:443` 裸连。系统代理开着也拦不住它，被墙域名照样 timeout。
2. **TUN 模式能救但别用**：TUN 在虚拟网卡层接管**一切**流量，应用无感——但运维坑多（见第四节），"昨天还好今天进不去"的元凶多半是它。
3. **正解 = 应用内代理**：VSCode 内核遵守 `http.proxy` 设置（含强制模式 `http.proxySupport: "on"`）。给这一个应用单独指路，谷歌流量精准走代理节点，国内流量零影响，代理软件一行配置不用改。

一句话记忆：**系统代理管不住 Electron，TUN 是大炮打蚊子还容易炸膛，应用内 http.proxy 才是手术刀。**

---

## 二、错误码速诊表（先对号入座）

| 错误 | 根因 | 修法 |
|---|---|---|
| `dial tcp ... timeout` | 域名被墙裸连（系统代理管不到） | → 第三节方案 A |
| `403 LOCATION_NOT_ELIGIBLE` | 某个 googleapis 子域名**掉进直连规则**，CN 出口被拒 | Clash 分流加该域名（见 4.5） |
| `400 User location is not supported` | 双层根因之一：①AI 扩展的 **Node 内置 fetch（undici）天生无视系统代理+环境变量**，直连 CN；②代理出口节点在受限区 | → settings.json 强制代理（4.1）+ 换节点（4.6） |

**判定技巧**：同一代理出口 IP 下，**网页 200 而 agent API 400** = 不是 IP 的问题，是请求没走代理（网络栈差异）。

---

## 三、探测流程（动手前 1 分钟，全部只读）

```bat
:: ① 确认代理软件的实际监听端口（Clash Verge 混合端口默认 7897，CFW/Mihomo 常见 7890）
netstat -ano | findstr "LISTENING" | findstr ":7897 :7890 :7891 :7892"

:: ② 定位应用用户配置目录（fork 应用都在 %APPDATA% 下以其名命名）
dir "%APPDATA%" | findstr /i "antigravity gravity"

:: ③ 验证代理端口真的能出网 + 出口国家
curl -x http://127.0.0.1:7897 -I https://www.google.com --max-time 8
curl -x http://127.0.0.1:7897 https://api.country.is/

:: ④ 测目标服务对该出口的态度（Gemini 网页对受限区会拒绝/重定向）
curl -s -x http://127.0.0.1:7897 -o NUL -w "HTTP %{http_code}" https://gemini.google.com/
```

- 端口实测为准：Clash Verge 混合端口可被改过，**别抄默认值**。
- 配置文件路径：`%APPDATA%\Antigravity\User\settings.json`（其他 fork 同理替换目录名）。
- 应用日志：`%APPDATA%\Antigravity\logs\language_server.log`（Go LS 的 googleapis 请求/错误全在这；`ERROR: logging before google.Init` 前缀是正常噪音）。

---

## 四、修复落地（按顺序做完即闭环）

### 4.1 settings.json 强制代理（最关键一步）
`%APPDATA%\Antigravity\User\settings.json`（不存在就新建）：

```json
{
  "http.proxy": "http://127.0.0.1:7897",
  "http.proxySupport": "on"
}
```

**为什么必须 `proxySupport: "on"`**：AI 扩展用的是 **Node 内置 fetch（undici）——它天生无视系统代理，也无视 HTTP_PROXY 环境变量**（undici 默认无 ProxyAgent）。只有 VSCode 的 proxySupport 强制模式能把它也按进代理。只设 `http.proxy` 而不开 "on" = 渲染端走代理但 AI 扩展仍直连。

### 4.2 应用内 UI 路径（备选）
`Ctrl + ,` 搜 proxy → **Http: Proxy** 填 `http://127.0.0.1:7897` → 重启。fork 裁剪了 UI 就直接改文件。

### 4.3 合并启动脚本（代理环境变量 + 汉化 + 启动 四合一）
语言服务器（Go LS）靠**环境变量**走代理；汉化包启动入口不带这些变量 → 换启动方式后 400 复发。标准启动脚本（示例放 `%LOCALAPPDATA%\AntigravityLauncher\start-cn-proxy.cmd`，**必须 CRLF + 无 BOM + 尽量纯 ASCII**，LF 或中文注释会让 cmd 拆错行）：

```bat
@echo off
set HTTP_PROXY=http://127.0.0.1:7897
set HTTPS_PROXY=http://127.0.0.1:7897
set ALL_PROXY=socks5://127.0.0.1:7897
set NO_PROXY=localhost,127.0.0.1,.xioui.icu
node "%LOCALAPPDATA%\AntigravityLauncher\ensure-proxy-setting.js"
node "<汉化包>\scripts\ensure_localized.js" --fix
set "EXE=%LOCALAPPDATA%\Programs\antigravity\Antigravity.exe"
start "" "%EXE%"
```

配套 `ensure-proxy-setting.js`（启动前自动检测并恢复 settings.json 的代理配置——应用更新重置配置后自愈）：

```js
const fs = require('fs');
const p = process.env.APPDATA + '\\Antigravity\\User\\settings.json';
const PROXY = 'http://127.0.0.1:7897';
let j = {};
try { j = JSON.parse(fs.readFileSync(p, 'utf8')); } catch (e) {}
if (j['http.proxy'] !== PROXY || j['http.proxySupport'] !== 'on') {
  j['http.proxy'] = PROXY; j['http.proxySupport'] = 'on';
  fs.writeFileSync(p, JSON.stringify(j, null, 2));
  console.log('[fix] proxy config restored');
}
```

### 4.4 订阅额度闭环（Google AI Pro 学割）
- 日本区学生割：**JP¥720/月 ≈ 30 元人民币**（75% off，原价 ¥2,900），最长锁 **4 年**；**申请截止 2026-12-31**。
- 学生认证通过者直接锁价；订阅确认页出现后 → **重启应用**解锁新模型。
- 模型档位（谷歌化学元素命名）：**Carbon（顶配长项目）> Neon（甜点日常深度）> Hydrogen（快速执行）> Argon（旧款）**。
- 订阅后 Gemini 4 系列首显"不可用" → **重启应用即解锁**（plan 权限启动时拉取）。
- 若 agent 执行仍报 `400 location`（IP/账号都是对的）：新模型按**账号区域**风控更严——用 Claude 系模型（走 Anthropic 路由不受影响）顶上，或改 Google 账号区域（pay.google.com，一年一次，需外区卡）。

### 4.5 Clash 分流补漏（403 时用）
部分 googleapis 子域名不在订阅规则里，掉进 `GEOIP,CN,DIRECT` 兜底 → CN 出口被拒。修法：Clash Verge **Merge.yaml**（持久增强层，订阅更新不覆盖）prepend `DOMAIN-SUFFIX,<掉链域名>,<代理组>`；改完**须在 Verge 界面重新激活订阅才生效**。已知需要补的：`daily-cloudcode-pa.googleapis.com`、`aicode.googleapis.com`、`antigravity.google`。

### 4.6 节点选择

### 4.7 出口乱跳实战（url-test 自动组是隐形杀手）
**现象**：一切配置正确（settings.json 代理、账号 JP、订阅生效），但 Gemini 检测在 **CHN(不支持) 与 SGP(支持) 之间乱跳**，agent 执行随机报 400 location not supported。

**根因**：订阅组典型结构 `Gemini → 节点选择 → 自动选择(url-test)`——url-test 每 600 秒按测速自动切换节点，节点池含**香港×9**（Gemini 不支持区，检测面板显示 CHN）。轮到 HK 出口的时间窗内，所有 agent 请求 400。**url-test 的目标是"最快"，完全不管"地区支持"**——写码业务无感、Gemini API 敏感。

**修法（两层手动固定，零配置文件改动）**：
1. 代理页 → 「节点选择」组 → 从「自动选择」改为**手动点选固定节点**（选测速最优的支持区节点，如 SG-HY2 延迟 85ms）
2. 「Gemini」组 → 指向「节点选择」跟随固定
3. 双保险：Clash Verge 设置里**关闭 IPv6**（杜绝双栈双出口分裂）

**验证**：地区检测连刷五次必须恒定 SGP/JP（一次 CHN 都不能有）。

![两层固定后的正确状态](images/proxy-group-fixed.png)
出口国家实测：`curl -x http://127.0.0.1:7897 https://api.country.is/`。SG/JP/US 均为支持区；**HK 不在**。高档模型（Gemini 4）对数据中心 IP 风控更严——换 JP 家宽节点可解。

### 4.8 终极方案：DNS 覆写 + TUN 模式（当所有"温和"手段都压不住时）

**实战终局**：settings.json 代理、proxySupport:"on"、环境变量、节点固定全部到位后，Gemini 检测仍在 CHN 与 SGP 之间乱跳——抓到两大实锤：

**实锤 A：订阅自带的 DNS 段是劣质配置**（grep 运行配置 dns 段即见）：
```yaml
default-nameserver: [114.114.114.114, 223.5.5.5, 119.29.29.29]   # 全是国内 DNS
ipv6: true                                                        # 双栈分裂
fake-ip-range: 28.0.0.1/8                                         # 畸形段(28.x 是公网 IP)
```
国内 DNS 解析 googleapis → CN 邻近/污染结果 → 不遵守代理的组件直连 → 检测 CHN。

**实锤 B：IPv4/IPv6 双栈出口分裂**——节点双栈出口（v6=SG、v4=CN 或节点切换），同一会话 200/400 乱跳。检测连刷验证：跳 CHN 即实锤。

**终极修法（Clash Verge 两开关）**：
1. **DNS 覆写开启**：Verge 弹窗警告"可能覆盖订阅自定义 DNS"→ 选「仍然开启」（覆盖的正是劣质配置）
2. **TUN 模式开启**（虚拟网卡开关，设置页网络设置区）：网卡层接管**一切**流量，不遵守代理规则的组件（Go LS / undici / gRPC）也强制进 mihomo 分流

TUN 三坑现状评估：火绒拦驱动→弹窗允许一次即可；IPv6 绕过→IPv6 已关不存在；自启失败→clash-verge-service 是 Windows 服务本来自启。**风险远低于 400 反复发作**。系统代理保持开（双保险）。

**TUN 位置**：设置页 → 系统设置区「虚拟网卡模式」开关（点后 Verge 自动重启内核加载，等 5-10 秒）：

![TUN 开关位置](images/tun-switch.png)

**验证**：地区检测连刷五次恒定 SGP/JP + agent 执行零 400。

**诊断注意**：Verge Rev 的运行配置是 **clash-verge.yaml（201KB）**，不是 config.yaml（701B 小文件）——验证规则是否生效必须 grep 对的文件；mihomo external-controller 默认未开，诊断走 Clash 日志文件（logs/service/sidecar_latest.log）。

### 4.9 FlClash 一体化迁移方案（v0.9.5+，台式机 / 笔记本 / 手机通用）

若用户使用或迁移至 **FlClash**（默认混合端口 `7890`），直接采用本仓库配套脚本（完整图文见 [docs/flclash-guide.md](docs/flclash-guide.md)）：

1. **退出 FlClash 后执行一键配置**（避免运行中的 FlClash 退出时覆盖 `shared_preferences.json`）：
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\apply-flclash-pc.ps1
   ```
   自动备份并写入 `mixed-port: 7890`、`ipv6: false`、`find-process-mode: strict`、TUN（`mtu: 1400`、`mips`/`cubic`、`dns-hijack: any:53`）、`bypassPrivateRoute: true`、纯国内 DoH（`doh.pub` + `dns.alidns.com`）+ 标准 `198.18.0.1/16` Fake-IP 覆写白名单，并同步 Antigravity `settings.json` 至 `http://127.0.0.1:7890`（`proxySupport: "on"`）。若原机配置过 Git 代理（如 `7897`），同步更新 `git config --global http.https://github.com/.proxy http://127.0.0.1:7890`。
2. **绑定通用覆写脚本 [`scripts/flclash-ai-stable.js`](scripts/flclash-ai-stable.js)**：
   - 入口：`工具 -> 进阶配置 -> </> 脚本` 导入保存 -> `配置 -> 订阅卡片 ⋮ -> 扩展 -> 扩展脚本` 选中（下方「附加规则」留空）。
   - 脚本采用通用地区/Emoji/城市名/高速协议正则（不写死特定节点名），自动剔除港澳俄中与流量公告项，构建独立的 `Gemini` / `ChatGPT` / `Claude` 支持区 `select` 组，锁定 `自动选择` 为 `select`，并置顶 3 条 Antigravity 进程级 `play.googleapis.com` `REJECT` 规则（不误伤浏览器及 Android Google Play）。
3. **停用旧代理并端到端验收**：退出 Clash Verge（严禁双 TUN 并行），启动 FlClash 并重启 Antigravity，执行：
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\verify-flclash-proxy.ps1
   ```
   验收标准：`127.0.0.1:7890`（`FlClashCore`）、`FlClash Meta Tunnel Up`、`198.18.x.x` Fake-IP、`ipv6=False`、遥测拦截 `3/3`、Google Terms 连测 3 次返回支持区（如 `Singapore`）、OpenAI `401` / Anthropic `401/405` / CloudCode `404`。
4. **双电脑同步与换订阅**：Windows 台式机与笔记本之间通过 FlClash `工具 -> 备份与恢复`（`backup.zip` 或 WebDAV）1:1 克隆，笔记本仅补跑 `apply-flclash-pc.ps1 -SkipFlClashAppConfig`；手机端只单独导入 `flclash-ai-stable.js`（勿用电脑 `backup.zip` 全量覆盖手机访问控制与纯 VPN 开关）；换新机场订阅后仅需在新订阅卡片 `⋮ -> 扩展 -> 扩展脚本` 重选该脚本即可。

---

## 五、坑清单（每个都真实咬过人）

| 坑 | 症状 | 规避 |
|---|---|---|
| **系统代理陷阱** | 系统代理开着，Electron 应用仍直连超时 | 不指望系统代理，应用内显式配置 |
| **undici fetch 陷阱** | 环境变量+系统代理全设了，AI 扩展的 fetch 仍直连 | 必须 `http.proxySupport: "on"` |
| **Go gRPC 陷阱** | 部分 gRPC 调用不读 HTTP_PROXY 环境变量 | 关键域名走 Clash 分流兜底（4.5） |
| **汉化/启动脚本无代理变量** | 换了第三方启动入口（汉化包 bat 等）后 400 复发 | 合并启动脚本统一注入（4.3） |
| **TUN 坑①②③** | 杀软拦驱动 / IPv6 绕过 / 自启失败 | 不用 TUN；真要用逐坑填 |
| **端口抄默认** | 教程 7890 实际 7897 | netstat 实测 |
| **proxy 缺协议头** | `127.0.0.1:7897` 不生效 | 必须带 `http://` |
| **JSON 改坏** | settings.json 语法错 → 设置全灭 | 改前备份，启动脚本带自愈 |
| **cmd 脚本编码** | LF/UTF-8/中文注释 → cmd 拆错行乱码 | CRLF + 无 BOM + 纯 ASCII |
| **中文路径进 cmd** | Git Bash 调中文 bat 报"不是内部或外部命令" | PowerShell `Start-Process -FilePath` |
| **应用更新重置** | 更新器重置快捷方式/可能重置配置 | 启动脚本自愈（4.3）+ 更新后点两次 |
| **订阅自带劣质 DNS** | 国内 DNS 池 + 畸形 fake-ip 段，解析污染 | DNS 覆写开启覆盖之 |
| **双栈出口分裂** | IPv4=CN、IPv6=SG 乱跳 | 关 IPv6 或 TUN 统一接管 |
| **诊断查错文件** | grep config.yaml(701B) 找不到规则误判 | Verge Rev 运行配置是 clash-verge.yaml |
| **汉化被更新冲掉** | 更新后界面回英文 | 启动脚本 ensure_localized --fix 自动重注入 |

---

## 六、更新存活表（应用自动更新后逐项核对）

| 项 | 更新后 | 依据 |
|---|---|---|
| settings.json | ✅ 存活 + 启动自愈 | 用户配置目录独立于安装目录 |
| 启动脚本/VBS/自愈 js | ✅ 存活 | 自建目录（AntigravityLauncher）更新器不认识 |
| 汉化 | ✅ 自动重注入 | ensure_localized --fix 每次启动跑 |
| 代理环境变量 | ✅ | 启动脚本每次注入 |
| 快捷方式 | ⚠️ 会被重置回裸 exe | **首次裸点中招一次 → 再点一次快捷方式自愈** |
| 订阅/云端模型 | ✅ | 账号级 |

---

## 七、一页速查

```
症状：VSCode 内核应用连不上被墙域名 / 400 location not supported
  → netstat 确认代理端口 → curl api.country.is 验出口国家
  → settings.json: {"http.proxy":"http://127.0.0.1:PORT","http.proxySupport":"on"}
  → 合并启动脚本(代理env+汉化+启动) → 重启 → 验证
  → 403=分流补域名(Merge.yaml) / 400=proxySupport on+换节点 / 订阅锁额度
  → 更新后失效 = 快捷方式重置(点两次自愈) + 配置自愈兜底
  → 反复复发 = DNS 覆写开启 + TUN 模式(终极方案 4.8)，系统代理保持双保险
```
