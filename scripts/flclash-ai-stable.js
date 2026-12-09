// FlClash 通用覆写脚本（桌面 PC + 笔记本 + 手机通用）
// 目标：
// 1. 稳定直通 ChatGPT / Claude / Gemini（含 Google Antigravity IDE），三者各自拥有独立非空壳支持区策略组，绝不因主节点切换香港或重启漂移而 400/403
// 2. 融合手机 FlClash 纯净 DoH + Fake-IP (198.18.0.1/16) 与防双栈/DNS 污染兜底（强制 ipv6: false、dns.ipv6: false、清除 services.googleapis.cn hosts）
// 3. 将「自动选择」从 url-test 转为 select 并置顶新加坡稳定节点，杜绝重启漂移回香港/日本
// 4. 精准拦截 Antigravity 后台 play.googleapis.com 异常上传流量（不影响浏览器与手机 Google Play）

function main(config) {
  if (!config || typeof config !== "object") return config;

  // --- 1. 核心网络与 DNS / IPv6 防污染加固 ---
  config.ipv6 = false;
  config["find-process-mode"] = "strict";
  config["unified-delay"] = true;
  config["tcp-concurrent"] = true;

  if (config.hosts && typeof config.hosts === "object") {
    delete config.hosts["services.googleapis.cn"];
  }

  if (!config.dns || typeof config.dns !== "object") {
    config.dns = {};
  }
  config.dns.enable = true;
  config.dns.ipv6 = false;
  config.dns["use-hosts"] = false;
  config.dns["use-system-hosts"] = false;
  config.dns["enhanced-mode"] = "fake-ip";
  config.dns["fake-ip-filter-mode"] = "blacklist";
  config.dns["prefer-h3"] = false;
  config.dns["respect-rules"] = false;

  // 纠正机场非标 28.0.0.1/8 网段，统一使用标准 RFC2544 198.18.0.1/16
  const fakeRange = String(config.dns["fake-ip-range"] || "");
  if (!fakeRange || !fakeRange.startsWith("198.18.")) {
    config.dns["fake-ip-range"] = "198.18.0.1/16";
  }

  // 删除机场写死的 127.0.0.1:1053，由 FlClash TUN dns-hijack 接管，避免与本机端口冲突
  const dnsListen = String(config.dns.listen || "");
  if (dnsListen.endsWith(":1053")) {
    delete config.dns.listen;
  }

  // 纯国内低延迟 Bootstrap DNS + 腾讯/阿里 DoH（与手机 FlClash 稳定基线一致）
  const dohServers = [
    "https://doh.pub/dns-query",
    "https://dns.alidns.com/dns-query",
  ];
  config.dns["default-nameserver"] = [
    "114.114.114.114",
    "223.5.5.5",
    "119.29.29.29",
  ];
  config.dns.nameserver = [...dohServers];
  config.dns["proxy-server-nameserver"] = [...dohServers];
  config.dns["direct-nameserver"] = [...dohServers];
  config.dns.fallback = [];

  // 合并基础 Fake-IP 过滤（含手机 ip过滤.txt 与 Windows NCSI / LAN / NTP 防误伤项）
  const baseFakeIpFilter = [
    "*.lan",
    "*.local",
    "*.localhost",
    "*.localdomain",
    "*.home.arpa",
    "+.msftconnecttest.com",
    "+.msftncsi.com",
    "dns.msftncsi.com",
    "www.msftncsi.com",
    "www.msftconnecttest.com",
    "time.*.com",
    "time.*.gov",
    "time.*.edu.cn",
    "time.*.apple.com",
    "ntp.*.com",
    "+.pool.ntp.org",
    "+.market.xiaomi.com",
    "+.heytapmobi.com",
    "+.vivo.com.cn",
    "+.vivo.com",
  ];
  const existingFakeIpFilter = Array.isArray(config.dns["fake-ip-filter"])
    ? config.dns["fake-ip-filter"]
    : [];
  config.dns["fake-ip-filter"] = [
    ...new Set([...baseFakeIpFilter, ...existingFakeIpFilter]),
  ];

  config.dns["fallback-filter"] = {
    geoip: true,
    "geoip-code": "CN",
    ipcidr: ["240.0.0.0/4", "0.0.0.0/32"],
    domain: ["+.google.com", "+.facebook.com", "+.youtube.com"],
  };

  // --- 2. 筛选支持区节点并构建独立 ChatGPT / Claude / Gemini 策略组 ---
  // 通用正则（兼容任意机场的国旗 Emoji、简繁体、城市名与英文缩写），剔除不支持地区与流量/到期提示伪节点
  const unsupportedRe =
    /🇭🇰|香港|\bHK[TG]?\b|Hong\s*Kong|🇲🇴|澳[门門]|\bMO\b|Macau|🇨🇳|中[国國]|大[陆陸]|回[国國]|\bCN\b|China|🇷🇺|俄[罗羅]斯|\bRU\b|Russia|白俄|\bBY\b|伊朗|\bIR\b|朝[鲜鮮]|\bKP\b|剩[余餘]|流量|到期|过期|過期|有效期|距离下次|重置|官[网網]|网址|網址|公告|客服|群[组組]|[频頻]道|过滤|故障|维护|維護|测速|測速/i;

  const allProxies = Array.isArray(config.proxies) ? config.proxies : [];
  const supportedNames = [];
  for (const p of allProxies) {
    const name = p && typeof p.name === "string" ? p.name.trim() : "";
    if (!name || unsupportedRe.test(name)) continue;
    if (!supportedNames.includes(name)) supportedNames.push(name);
  }

  const rankNodes = (list, scoreFn) =>
    [...list].sort((a, b) => scoreFn(a) - scoreFn(b));

  const isSG = (s) => /🇸🇬|新加坡|[狮獅]城|\bSG\b|Singapore/i.test(s);
  const isJP = (s) => /🇯🇵|日本|[东東]京|大阪|埼玉|\bJP\b|Japan|Tokyo|Osaka/i.test(s);
  const isUS = (s) => /🇺🇸|美[国國西东東]|洛杉[矶磯]|圣何塞|西雅[图圖]|硅谷|[纽紐][约約]|\bUSA?\b|\bLA\b|United\s*States/i.test(s);
  const isTW = (s) => /🇹🇼|台[湾灣北]|新北|彰化|\bTW\b|Taiwan/i.test(s);
  const isKR = (s) => /🇰🇷|[韩韓][国國]|首[尔爾]|\bKR\b|Korea|Seoul/i.test(s);
  const isUK = (s) => /🇬🇧|英[国國]|[伦倫]敦|\b(?:UK|GB)\b|Britain|London/i.test(s);
  const isEUorCA = (s) => /🇨🇦|🇩🇪|🇫🇷|🇳🇱|加拿大|德[国國]|法[国國]|荷[兰蘭]|法兰克福|\b(?:CA|DE|FR|NL)\b/i.test(s);
  const isFastProto = (s) => /HY2|Hysteria|Reality|IEPL|IPLC/i.test(s);
  const isGPT = (s) => /GPT|OpenAI|AI/i.test(s);

  // 通用三组排序（不写死特定机场节点名）：优先新/日/美高速节点，其次其他支持区；手动切换后 FlClash 会记住你的选择
  const geminiNodes = rankNodes(supportedNames, (s) => {
    if (isSG(s) && isFastProto(s)) return 0;
    if (isJP(s) && isFastProto(s)) return 1;
    if (isUS(s) && isFastProto(s)) return 2;
    if (isSG(s)) return 3;
    if (isJP(s)) return 4;
    if (isUS(s)) return 5;
    if (isTW(s) || isKR(s)) return 6;
    if (isUK(s) || isEUorCA(s)) return 7;
    return 8;
  });

  const gptNodes = rankNodes(supportedNames, (s) => {
    if (isSG(s) && isFastProto(s)) return 0;
    if (isJP(s) && isFastProto(s)) return 1;
    if (isUS(s) && isFastProto(s)) return 2;
    if (isKR(s) && isFastProto(s)) return 3;
    if (isSG(s) && isGPT(s)) return 4;
    if (isUS(s) && isGPT(s)) return 5;
    if (isSG(s)) return 6;
    if (isUS(s) || isJP(s)) return 7;
    if (isTW(s) || isKR(s) || isUK(s) || isEUorCA(s)) return 8;
    return 9;
  });

  const claudeNodes = rankNodes(supportedNames, (s) => {
    if (isSG(s) && isFastProto(s)) return 0;
    if (isUS(s) && isFastProto(s)) return 1;
    if (isJP(s) && isFastProto(s)) return 2;
    if (isUS(s) && isGPT(s)) return 3;
    if (isSG(s) && isGPT(s)) return 4;
    if (isSG(s)) return 5;
    if (isUS(s) || isJP(s)) return 6;
    if (isUK(s) || isEUorCA(s) || isTW(s) || isKR(s)) return 7;
    return 8;
  });

  if (!Array.isArray(config["proxy-groups"])) {
    config["proxy-groups"] = [];
  }
  const groups = config["proxy-groups"];

  // 锁定「自动选择」为手动 select 并优先排支持区高速节点，防止重启后 URLTest 回落香港
  const autoGroup = groups.find((g) => g && g.name === "自动选择");
  if (autoGroup) {
    autoGroup.type = "select";
    delete autoGroup.url;
    delete autoGroup.interval;
    delete autoGroup.tolerance;
    delete autoGroup.lazy;
    if (Array.isArray(autoGroup.proxies) && autoGroup.proxies.length > 0) {
      const cleaned = autoGroup.proxies.filter((n) => n && !unsupportedRe.test(n));
      const baseList = cleaned.length > 0 ? cleaned : autoGroup.proxies;
      autoGroup.proxies = rankNodes(baseList, (s) =>
        isSG(s) && isFastProto(s) ? 0 : isSG(s) ? 1 : isJP(s) && isFastProto(s) ? 2 : isJP(s) ? 3 : isUS(s) ? 4 : 5
      );
    }
  }

  const upsertAiGroup = (groupName, orderedNodes, insertAfterNames) => {
    if (orderedNodes.length === 0) return;
    const existing = groups.find((g) => g && g.name === groupName);
    if (existing) {
      existing.type = "select";
      delete existing.url;
      delete existing.interval;
      delete existing.tolerance;
      existing.proxies = [...orderedNodes];
      return;
    }
    const newGroup = {
      name: groupName,
      type: "select",
      proxies: [...orderedNodes],
    };
    let insertIdx = -1;
    for (const anchor of insertAfterNames) {
      const idx = groups.findIndex((g) => g && g.name === anchor);
      if (idx !== -1) {
        insertIdx = idx + 1;
        break;
      }
    }
    if (insertIdx !== -1) {
      groups.splice(insertIdx, 0, newGroup);
    } else {
      groups.unshift(newGroup);
    }
  };

  upsertAiGroup("Gemini", geminiNodes, ["ChatGPT", "自动选择", "节点选择"]);
  upsertAiGroup("ChatGPT", gptNodes, ["自动选择", "节点选择"]);
  upsertAiGroup("Claude", claudeNodes, ["ChatGPT", "Gemini", "自动选择", "节点选择"]);

  // --- 3. 置顶精准分流规则（遥测拦截 + Claude + ChatGPT + Gemini/Antigravity） ---
  const hasGroup = (name) => groups.some((g) => g && g.name === name);
  const geminiTarget = hasGroup("Gemini") ? "Gemini" : "节点选择";
  const gptTarget = hasGroup("ChatGPT") ? "ChatGPT" : "节点选择";
  const claudeTarget = hasGroup("Claude") ? "Claude" : "节点选择";

  const topRules = [
    // Antigravity 后台遥测精准拦截（仅匹配进程+域名，不影响浏览器和 Google Play）
    "AND,((DOMAIN,play.googleapis.com),(PROCESS-NAME,language_server.exe)),REJECT",
    "AND,((DOMAIN,play.googleapis.com),(PROCESS-NAME,language_server_windows_x64.exe)),REJECT",
    "AND,((DOMAIN,play.googleapis.com),(PROCESS-NAME,Antigravity.exe)),REJECT",

    // Claude / Anthropic（Web + Desktop + Claude Code CLI + API）
    `DOMAIN-SUFFIX,anthropic.com,${claudeTarget}`,
    `DOMAIN-SUFFIX,claude.ai,${claudeTarget}`,
    `DOMAIN-SUFFIX,claude.com,${claudeTarget}`,
    `DOMAIN-SUFFIX,claudeusercontent.com,${claudeTarget}`,
    `DOMAIN-SUFFIX,clau.de,${claudeTarget}`,
    `DOMAIN,cdn.usefathom.com,${claudeTarget}`,
    `DOMAIN,servd-anthropic-website.b-cdn.net,${claudeTarget}`,

    // ChatGPT / OpenAI（Web + API + Codex + Sora + 登录验证）
    `DOMAIN-SUFFIX,openai.com,${gptTarget}`,
    `DOMAIN-SUFFIX,chatgpt.com,${gptTarget}`,
    `DOMAIN-SUFFIX,chat.com,${gptTarget}`,
    `DOMAIN-SUFFIX,oaistatic.com,${gptTarget}`,
    `DOMAIN-SUFFIX,oaiusercontent.com,${gptTarget}`,
    `DOMAIN-SUFFIX,sora.com,${gptTarget}`,
    `DOMAIN-SUFFIX,openai.com.cdn.cloudflare.net,${gptTarget}`,
    `DOMAIN-SUFFIX,chatgpt.livekit.cloud,${gptTarget}`,
    `DOMAIN-SUFFIX,host.livekit.cloud,${gptTarget}`,
    `DOMAIN-SUFFIX,turn.livekit.cloud,${gptTarget}`,
    `DOMAIN,openai-api.arkoselabs.com,${gptTarget}`,
    `DOMAIN,openaiapi-site.azureedge.net,${gptTarget}`,
    `DOMAIN,openaicom-api-bdcpf8c6d2e9atf6.z01.azurefd.net,${gptTarget}`,
    `DOMAIN,openaicomproductionae4b.blob.core.windows.net,${gptTarget}`,
    `DOMAIN,production-openaicom-storage.azureedge.net,${gptTarget}`,
    `DOMAIN,openaicom.imgix.net,${gptTarget}`,
    `DOMAIN,o33249.ingest.sentry.io,${gptTarget}`,
    `DOMAIN-KEYWORD,openaicom-api,${gptTarget}`,

    // Gemini & Antigravity / Google Cloud Code 核心域名统一收敛
    `DOMAIN-SUFFIX,antigravity.google,${geminiTarget}`,
    `DOMAIN-SUFFIX,cloudcode-pa.googleapis.com,${geminiTarget}`,
    `DOMAIN-SUFFIX,daily-cloudcode-pa.googleapis.com,${geminiTarget}`,
    `DOMAIN-SUFFIX,aicode.googleapis.com,${geminiTarget}`,
    `DOMAIN-SUFFIX,generativelanguage.googleapis.com,${geminiTarget}`,
    `DOMAIN-SUFFIX,aistudio.google.com,${geminiTarget}`,
    `DOMAIN-SUFFIX,ai.google.dev,${geminiTarget}`,
    `DOMAIN-SUFFIX,gemini.google.com,${geminiTarget}`,
    `DOMAIN-SUFFIX,gemini.google,${geminiTarget}`,
    `DOMAIN-SUFFIX,makersuite.google.com,${geminiTarget}`,
    `DOMAIN-SUFFIX,notebooklm.google.com,${geminiTarget}`,
    `DOMAIN-SUFFIX,notebooklm.google,${geminiTarget}`,
    `DOMAIN-SUFFIX,deepmind.google,${geminiTarget}`,
    `DOMAIN-SUFFIX,deepmind.com,${geminiTarget}`,
    `DOMAIN-SUFFIX,labs.google,${geminiTarget}`,
    `DOMAIN-SUFFIX,jules.google,${geminiTarget}`,
    `DOMAIN-SUFFIX,jules.google.com,${geminiTarget}`,
    `DOMAIN-SUFFIX,googleapis.com,${geminiTarget}`,
    `DOMAIN-SUFFIX,googleusercontent.com,${geminiTarget}`,
    `DOMAIN-SUFFIX,l.google.com,${geminiTarget}`,
  ];

  const existingRules = Array.isArray(config.rules) ? config.rules : [];
  const topSet = new Set(topRules);
  config.rules = [
    ...topRules,
    ...existingRules.filter((r) => !topSet.has(String(r).trim())),
  ];

  return config;
}
