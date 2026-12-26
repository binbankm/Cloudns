# Cloudns

[English](README.md) | **简体中文**

Cloudns 是一个管理 Cloudflare 账户的原生 iOS App：域名与 DNS、安全与规则、Workers、Pages 与存储，外加一组网络工具。App 直接从你的设备调用 Cloudflare 官方 API，中间没有任何服务器。

> Cloudns 是第三方 App，与 Cloudflare 公司没有关联，也未获其背书。

---

## 功能

### 首页
- 账户概览：域名、计算、存储、隧道四张卡片，各自加载、各自报错。
- **需要关注**：Cloudflare 正在发生的故障、已过期 / 签发失败 / 14 天内到期的证书、最近一次失败的 Pages 部署、等待修改 NS 的域名、已暂停的域名、忘了关开发模式的域名。
- 登录账号能访问多个 Cloudflare 账户时，可在首页切换。

### 域名
- 域名详情页顶部有**快捷操作**（清除全部缓存、开发模式、Under Attack 模式、暂停 Cloudflare），并可**搜索**所有设置项。
- DNS 记录（含 SRV、TLSA、SMIMEA、SSHFP、DS、CERT、DNSKEY、NAPTR、URI 等结构化类型）、DNSSEC、DNS 设置、导入导出。
- SSL/TLS 概览与边缘证书；速度、缓存、网络、Scrape Shield 设置；健康检查；负载均衡；Email Routing。
- 待激活域名可重新检查 NS。

### 安全与规则
- WAF 自定义规则、托管规则集与覆盖、限速、IP 访问规则、客户端安全（Page Shield）。
- Transform、缓存、重定向、Origin、配置、压缩、自定义错误规则；Snippets；批量重定向。
- 规则可直接编辑、调整顺序。

### 平台
- 计算与应用：Workers（代码、路由、Cron 触发器、实时日志）、Pages（部署、回滚、域名、构建设置）、Durable Objects、Queues、Hyperdrive。
- 存储与数据库：KV、R2、D1。
- AI：Workers AI、AI Gateway。
- Zero Trust 与安全：隧道、Access、Gateway、Turnstile。
- 规则与通知：通知策略（新建、编辑、启停）。
- 账户：注册商、成员、审计日志。

### 工具
DNS 查询与传播检测（DoH）、Whois/RDAP、IP 查询、HTTP 头与 TLS 证书检查、Cloudflare IP 段、边缘追踪与延迟、CIDR 计算器。

### 小组件
域名统计（iOS 17 起可选择域名，显示数据更新于多久前，超过 1 小时变灰）、Workers、Pages、Cloudflare 状态、快捷操作。

---

## 套餐说明

Cloudns 按**每个域名的 Cloudflare 套餐**（Free、Pro、Business、Enterprise）区分功能。这不是 App 内购，App 本身免费。

- 套餐从域名的订阅信息读取；判断不出时显示“未知”，并且不拦任何功能。
- Cloudflare 标为不可修改的设置会置灰并说明原因；需要更高套餐的功能会标注“需要 Pro”等；规则列表显示已用数量和套餐上限。
- 套餐限制来自 Cloudflare 公开文档；文档没写明的一律不拦。

---

## 隐私

- 用 Cloudflare 账户邮箱和 Global API Key 登录。Key 只存在本机钥匙串（仅限本设备），只发送给 `api.cloudflare.com`。
- 不集成任何统计、广告、崩溃上报 SDK。部分工具会把你输入的内容发给它所依赖的公共服务（例如 DoH 解析服务、IP 查询服务）。

---

## 语言

阿拉伯语、简体中文、繁体中文、英语、法语、德语、意大利语、日语、韩语、葡萄牙语（巴西）、俄语、西班牙语。App 跟随你在系统“设置”中为它选择的语言。

---

## 系统要求与技术

- iOS 16.0 及以上（iPhone、iPad）。部分功能需要更新的系统：小组件选择域名需 iOS 17，标签栏滚动收起需 iOS 26。
- Swift + SwiftUI，`async/await`，视图模型统一 `@MainActor`；Swift 5 语言模式，开启完整的严格并发检查。
- 使用 Xcode 26 构建。

---

## 构建

1. 克隆仓库，用 Xcode 26 打开 `Cloudns.xcodeproj`。
2. 选择 `Cloudns` scheme 和模拟器或真机，运行即可。
3. 真机运行需要换成你自己的 Team 和 Bundle ID；App 与小组件共用 App Group（`group.com.lbyan.Cloudns`），如改用自己的 App Group，两个 target 的 entitlements 都要改。

### 持续集成
`.github/workflows/ci.yml` 在 GitHub 的 macOS 运行器上执行：
- 按仓库 `.swiftlint.yml` 跑 SwiftLint（有任何违规即失败）；
- 未签名 Release 构建，打包为 `Cloudns-v2-unsigned.ipa`；
- 在 iPhone 模拟器上跑单元测试（`CloudnsTests`）；
- 截图（`CloudnsUITests/ScreenshotTests`）：iPhone 与 iPad、浅色与深色、简体中文，使用仅 Debug 可用的演示模式和示例数据。

---

## 许可证

MIT，见 [LICENSE](LICENSE)。
