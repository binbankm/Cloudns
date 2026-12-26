import UIKit
import XCTest

/// Captures third-level pages and sheets through the Debug-only `DemoGallery` harness:
/// each page is opened directly with `-CloudnsGalleryPage <key>` in demo mode (local sample data,
/// no network, no real key), then screenshotted. Complements the tap-through `SubpageScreenshotTests`.
/// Files are `<device>-<variant>-g-<key>.png`; `manifest-gallery-<device>-<variant>.txt` maps them to titles.
@MainActor
final class GalleryScreenshotTests: XCTestCase {
    private var theme: String { ProcessInfo.processInfo.environment["CLOUDNS_THEME"] ?? "light" }
    private var accent: String { ProcessInfo.processInfo.environment["CLOUDNS_ACCENT"] ?? "orange" }
    private var variant: String { accent == "orange" ? theme : "\(theme)-\(accent)" }
    private var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone" }

    /// (key, title, is sheet). Must match the keys handled by `DemoGallery`.
    static let firstHalf: [(String, String, Bool)] = [
        ("worker-detail", "Worker 详情", false),
        ("worker-bindings", "Worker 资源绑定", false),
        ("worker-attach-binding", "绑定资源（Worker）", true),
        ("worker-deployments", "Worker 部署历史", false),
        ("worker-routes", "Worker 域名与路由", false),
        ("worker-attach-domain", "绑定域名（Worker）", true),
        ("worker-secrets", "Worker 变量与 Secret", false),
        ("worker-add-variable", "添加变量 / 密钥", true),
        ("worker-edit-variable", "编辑变量", true),
        ("worker-source", "Worker 源代码", false),
        ("worker-tail", "Worker 实时日志", false),
        ("worker-tail-event", "日志事件详情", true),
        ("worker-test", "Worker 测试调用", false),
        ("worker-triggers", "Worker Cron 触发器", false),
        ("worker-add-cron", "添加 Cron 触发器", true),
        ("worker-analytics", "Worker 分析", false),
        ("worker-create", "新建 Worker", true),
        ("pages-detail", "Pages 项目详情", false),
        ("pages-bindings", "Pages 资源绑定", false),
        ("pages-attach-binding", "绑定资源（Pages）", true),
        ("pages-build-config", "Pages 构建配置", true),
        ("pages-deployment", "Pages 部署详情", false),
        ("pages-deployments", "Pages 部署历史", false),
        ("pages-domains", "Pages 自定义域名", false),
        ("pages-add-domain", "添加自定义域名（Pages）", true),
        ("pages-variables", "Pages 变量与 Secret", false),
        ("pages-add-variable", "添加变量（Pages）", true),
        ("pages-analytics", "Pages 分析", false),
        ("pages-create", "新建 Pages 项目", true),
        ("queue-detail", "队列详情", false),
        ("queue-create", "新建队列", true),
        ("do-detail", "Durable Objects 详情", false),
        ("ai-gateway-detail", "AI Gateway 详情", false),
        ("ai-gateway-create", "新建网关", true),
        ("ai-gateway-edit", "编辑网关", true),
        ("workers-ai-playground", "Workers AI 试用", true),
        ("alerting-editor", "通知策略编辑", true),
        ("alerting-new", "新建通知策略", true),
        ("d1-console", "D1 控制台", false),
        ("d1-table", "D1 数据表", false),
        ("d1-row-editor", "D1 行编辑", true),
        ("d1-create", "新建 D1 数据库", true),
        ("hyperdrive-detail", "Hyperdrive 详情", false),
        ("hyperdrive-edit", "编辑 Hyperdrive", true),
        ("hyperdrive-create", "新建 Hyperdrive", true),
        ("kv-create", "新建 KV 命名空间", true),
        ("kv-keys", "KV 键列表", false),
        ("kv-value", "KV 值详情", false),
        ("kv-add-key", "添加 KV 键", true),
        ("r2-detail", "R2 存储桶详情", false),
        ("r2-upload", "上传对象", true),
        ("r2-object", "对象信息", true),
        ("r2-settings", "存储桶设置", false),
        ("r2-lifecycle", "R2 生命周期规则", true),
        ("r2-attach-domain", "绑定自定义域名（R2）", true),
        ("r2-edit-domain", "编辑自定义域名（R2）", true),
        ("r2-cors", "添加 CORS 规则", true),
        ("r2-create", "新建 R2 存储桶", true),
        ("access-detail", "Access 应用详情", false),
        ("access-add", "新建 Access 应用", true),
        ("access-edit", "编辑 Access 应用", true),
        ("access-policy", "Access 策略编辑", true),
        ("redirect-list-create", "新建重定向列表", true),
        ("redirect-list-detail", "重定向列表详情", false),
        ("redirect-item-add", "添加重定向条目", true),
        ("gateway-rule-add", "新建 Gateway 规则", true),
        ("gateway-rule-edit", "编辑 Gateway 规则", true),
        ("tunnel-detail", "隧道详情", false)
    ]

    static let secondHalf: [(String, String, Bool)] = [
        ("tunnel-ingress", "添加入口规则", true),
        ("tunnel-create", "新建隧道", true),
        ("turnstile-detail", "Turnstile 详情", false),
        ("turnstile-edit", "编辑 Turnstile", true),
        ("turnstile-create", "新建 Turnstile", true),
        ("dns-export", "导出区域文件", true),
        ("dns-presets", "DNS 预设", true),
        ("zone-analytics", "域名流量分析", false),
        ("waf-add", "新建 WAF 规则", true),
        ("waf-edit", "编辑 WAF 规则", true),
        ("ratelimit-add", "新建速率限制规则", true),
        ("ratelimit-edit", "编辑速率限制规则", true),
        ("ip-rule-add", "新建 IP 访问规则", true),
        ("managed-override", "托管规则覆盖设置", true),
        ("healthcheck-new", "新建健康检查", true),
        ("healthcheck-edit", "编辑健康检查", true),
        ("pageshield-resource", "客户端安全资源详情", false),
        ("pageshield-policy", "内容安全规则编辑", true),
        ("origin-certs", "源服务器证书", false),
        ("origin-cert-detail", "源服务器证书详情", false),
        ("origin-cert-create", "创建源服务器证书", true),
        ("custom-cert-upload", "上传自定义证书", true),
        ("cache-rules", "缓存规则", false),
        ("cache-rule-add", "新建缓存规则", true),
        ("transform-rules", "转换规则", false),
        ("transform-rule-add", "新建转换规则", true),
        ("redirect-rules", "重定向规则", false),
        ("redirect-rule-add", "新建重定向规则", true),
        ("origin-rules", "Origin 规则", false),
        ("config-rules", "配置规则", false),
        ("compression-rules", "压缩规则", false),
        ("custom-error-rules", "自定义错误规则", false),
        ("phase-rule-origin", "新建 Origin 规则", true),
        ("phase-rule-config", "新建配置规则", true),
        ("phase-rule-compression", "新建压缩规则", true),
        ("phase-rule-errors", "新建自定义错误规则", true),
        ("custom-error-assets", "自定义错误资源", false),
        ("custom-error-asset-new", "新建自定义错误资源", true),
        ("snippets", "Snippets 代码片段", false),
        ("snippet-editor", "Snippet 编辑", true),
        ("snippet-bind", "添加 Snippet 触发规则", true),
        ("email-rule-add", "新建邮件路由规则", true),
        ("email-address-add", "添加目标邮箱", true),
        ("lb-add", "创建负载均衡器", true),
        ("lb-edit", "编辑负载均衡器", true),
        ("lb-pool-add", "新建源站池", true),
        ("lb-pool-edit", "编辑源站池", true),
        ("lb-monitor-add", "新建健康监视器", true),
        ("lb-monitor-edit", "编辑健康监控", true),
        ("speed", "速度优化", false),
        ("add-zone", "添加域名", true),
        ("accounts", "账号管理", false),
        ("app-lock", "应用锁定", false),
        ("cf-status", "全球系统状态", false),
        ("feedback", "意见反馈与支持", false),
        ("member-invite", "邀请成员", true),
        ("audit-log-detail", "审计日志详情", true),
        ("tool-ip-ranges", "Cloudflare 官方 IP 段", false),
        ("tool-trace", "链路追踪", false),
        ("tool-cidr", "CIDR 计算器", false),
        ("tool-cert", "SSL 证书分析", false),
        ("tool-dig", "DNS Dig", false),
        ("tool-propagation", "DNS 生效探测", false),
        ("tool-latency", "边缘延迟测试", false),
        ("tool-http", "HTTP 头检查", false),
        ("tool-ip", "IP 与 ASN", false),
        ("tool-whois", "WHOIS", false),
        ("email-routing", "电子邮件路由", false),
        ("url-normalization", "URL 规范化", false),
        ("managed-transforms", "托管 Transform", false),
        ("origin-pulls", "回源认证 AOP", false),
        ("custom-hostnames", "自定义主机名", false),
        ("logpush-zone", "Logpush（域名）", false),
        ("logpush-account", "Logpush（账户）", false),
        ("access-groups", "Access 组", false),
        ("access-idps", "身份提供商", false),
        ("gateway-lists", "Gateway 列表", false),
        ("tunnel-routes", "Tunnel 私网路由", false),
        ("virtual-networks", "虚拟网络", false),
        ("ai-gateway-logs", "AI Gateway 日志", false),
        ("webhook-add", "新建告警 Webhook", true),
        ("queue-consumer-add", "新建队列消费者", true),
        ("queue-test-message", "发送测试消息", true)
    ]

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    func testGalleryFirstHalf() { capture(Self.firstHalf) }

    func testGallerySecondHalf() { capture(Self.secondHalf) }

    private func capture(_ pages: [(String, String, Bool)]) {
        for (key, title, isSheet) in pages {
            let app = XCUIApplication()
            app.launchArguments = [
                "-AppleLanguages", "(zh-Hans)",
                "-AppleLocale", "zh_CN",
                "-themePreference", theme,
                "-themeColor", accent,
                "-CloudnsDemoMode",
                "-CloudnsGalleryPage", key
            ]
            app.launch()
            // Sheets animate in after the host appears; demo requests answer locally.
            sleep(isSheet ? 4 : 3)
            snap(app, key: key, title: title)
            app.terminate()
        }
    }

    private func snap(_ app: XCUIApplication, key: String, title: String) {
        let shot = app.screenshot()
        let file = "\(device)-\(variant)-g-\(key)"
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = file
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty else { return }
        let folder = URL(fileURLWithPath: dir)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? shot.pngRepresentation.write(to: folder.appendingPathComponent("\(file).png"))
        let manifest = folder.appendingPathComponent("manifest-gallery-\(device)-\(variant).txt")
        let line = "\(file).png\t\(title)\n"
        if let handle = try? FileHandle(forWritingTo: manifest) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: manifest)
        }
    }
}
