import SwiftUI

// MARK: - App symbol table

/// The only place SF Symbol names are written. Every `Image(systemName:)`, `Label(systemImage:)` and icon
/// parameter takes a constant from here, so one concept has one symbol and one symbol has one meaning.
///
/// List-entry icons are drawn outlined by `ListRowIcon` (it drops a `.fill` suffix when an outline exists);
/// `.fill` forms are kept for status and selected states. Every name exists in SF Symbols 4 (iOS 16).
/// `SymbolTableTests` checks availability and uniqueness, and `NoRawSymbolTests` fails if a raw symbol
/// string appears anywhere else in the source.
public enum AppSymbol {
    // MARK: Actions

    // Actions: one symbol per verb, used in menus, swipe actions, toolbars and buttons.
    public static let add = "plus"
    public static let insert = "plus.circle"
    public static let remove = "minus.circle"
    public static let delete = "trash"
    public static let edit = "pencil"
    public static let copy = "doc.on.doc"
    public static let share = "square.and.arrow.up"
    public static let importFile = "square.and.arrow.down"
    public static let saveToFiles = "folder"
    public static let purge = "xmark.bin"
    public static let refresh = "arrow.clockwise"
    public static let sync = "arrow.triangle.2.circlepath"
    public static let reset = "arrow.counterclockwise"
    public static let rollback = "arrow.uturn.backward"
    public static let pause = "pause.circle"
    public static let resume = "play.circle"
    public static let run = "play.fill"
    public static let moveUp = "arrow.up"
    public static let moveDown = "arrow.down"
    public static let search = "magnifyingglass"
    public static let filter = "line.3.horizontal.decrease"
    public static let filterActive = "line.3.horizontal.decrease.circle.fill"
    public static let more = "ellipsis.circle"
    public static let close = "xmark"
    public static let clearText = "xmark.circle.fill"
    public static let select = "checkmark"
    public static let reveal = "eye"
    public static let conceal = "eye.slash"
    public static let externalLink = "arrow.up.right"
    public static let openInSafari = "safari"
    public static let upgrade = "arrow.up.forward.app"
    public static let documentation = "book"
    public static let help = "questionmark.circle"
    public static let addMember = "person.badge.plus"
    public static let removeMember = "person.badge.minus"
    public static let next = "arrow.right"

    // MARK: Navigation

    // Navigation: tab bar, disclosure and settings.
    public static let back = "chevron.left"
    public static let disclosure = "chevron.right"
    public static let collapse = "chevron.up"
    public static let expandCollapse = "chevron.up.chevron.down"
    public static let tabDashboard = "square.grid.2x2"
    public static let tabDomains = "globe.asia.australia"
    public static let tabPlatform = "square.stack.3d.up"
    public static let tabTools = "terminal"
    public static let settings = "gearshape"

    // MARK: Status

    // Status: always paired with a fixed `StatusTone` color (never the theme color).
    public static let success = "checkmark.circle.fill"
    public static let warning = "exclamationmark.triangle.fill"
    public static let error = "xmark.octagon.fill"
    public static let paused = "pause.circle.fill"
    public static let pending = "hourglass"
    public static let info = "info.circle"
    public static let offline = "wifi.slash"
    public static let cloud = "cloud.fill"
    public static let dnsOnly = "cloud"
    public static let legendDot = "circle.fill"
    public static let current = "circle.circle.fill"
    public static let primary = "star.fill"
    /// Favourite domain toggle (outline when off, filled when on).
    public static let favorite = "bookmark"
    public static let favoriteSelected = "bookmark.fill"
    public static let certificateExpiring = "clock.badge.exclamationmark"
    public static let certificateProblem = "lock.trianglebadge.exclamationmark.fill"
    public static let cloudflareIncident = "exclamationmark.icloud.fill"
    public static let securityAlert = "exclamationmark.shield.fill"
    public static let attackOff = "shield.slash"
    public static let step1 = "1.circle.fill"
    public static let step2 = "2.circle.fill"
    public static let step3 = "3.circle.fill"
    public static let step4 = "4.circle.fill"

    // MARK: Domains & DNS

    // Domains, DNS, routing and email.
    public static let domain = "globe"
    public static let dnsRecords = "server.rack"
    public static let dnssec = "checkmark.shield.fill"
    public static let verified = "checkmark.shield"
    public static let network = "network"
    public static let ipRanges = "rectangle.connected.to.line.below"
    public static let ipAccess = "checklist"
    public static let routing = "arrow.triangle.branch"
    public static let redirect = "arrow.turn.up.right"
    public static let redirectTarget = "arrow.turn.down.right"
    public static let transform = "arrow.triangle.swap"
    public static let tunnel = "arrow.left.arrow.right"
    public static let link = "link"
    public static let attach = "link.badge.plus"
    public static let location = "location.fill"
    public static let locationCircle = "location.circle.fill"
    public static let globeAmericas = "globe.americas.fill"
    public static let map = "map.fill"
    public static let target = "target"
    public static let backToDomain = "globe.badge.chevron.backward"
    public static let presets = "wand.and.stars"
    public static let email = "envelope.fill"
    public static let emailBadge = "envelope.badge.fill"
    public static let emailShield = "at"
    public static let send = "paperplane.fill"
    public static let catchAll = "tray.fill"
    public static let inbox = "tray"
    public static let upload = "tray.and.arrow.up"
    public static let produce = "arrow.up.circle.fill"
    public static let consume = "arrow.down.circle.fill"
    public static let produceArrow = "arrow.up.right.circle.fill"
    public static let forwardCircle = "arrow.right.circle.fill"
    public static let upDown = "arrow.up.arrow.down"
    public static let upDownSquare = "arrow.up.arrow.down.square.fill"
    public static let curve = "point.topleft.down.curvedto.point.bottomright.up"

    // MARK: Security

    // Security, SSL and access.
    public static let shield = "shield.fill"
    public static let waf = "xmark.shield"
    public static let managedRuleset = "shield"
    public static let boltShield = "bolt.shield.fill"
    public static let appLock = "lock.shield.fill"
    public static let lockShield = "lock.shield"
    public static let lock = "lock.fill"
    public static let key = "key.fill"
    public static let access = "person.badge.key.fill"
    public static let personKey = "person.badge.key"
    public static let rateLimit = "hand.raised.fill"
    public static let securitySettings = "slider.horizontal.3"
    public static let scrapeShield = "eye.slash.fill"
    public static let clientSide = "doc.text.magnifyingglass"
    public static let flame = "flame.fill"
    public static let cpu = "cpu.fill"
    public static let faceID = "faceid"
    public static let touchID = "touchid"

    // MARK: Account

    // Account, app settings and empty states.
    public static let haptics = "hand.tap.fill"

    // MARK: Security

    // Security, SSL and access.
    public static let turnstile = "person.badge.shield.checkmark.fill"
    public static let certificate = "checkmark.seal.fill"
    public static let seal = "seal.fill"
    public static let leaf = "leaf.fill"
    public static let healthCheck = "heart.text.square.fill"
    public static let heartbeat = "waveform.path.ecg"

    // MARK: Performance

    // Speed, caching, media and analytics.
    public static let speed = "hare.fill"
    public static let cache = "tray.full.fill"
    public static let cacheRules = "tray.and.arrow.down.fill"
    public static let cacheLevel = "square.3.layers.3d"
    public static let compression = "archivebox"
    public static let tieredCache = "square.stack.3d.up.fill"
    public static let developmentMode = "hammer.fill"
    public static let image = "photo.fill"
    public static let photo = "photo"
    public static let film = "film"
    public static let textFormat = "f.cursive"
    public static let stopwatch = "stopwatch.fill"
    public static let timer = "timer"
    public static let clock = "clock"
    public static let history = "clock.arrow.circlepath"
    public static let schedule = "clock.arrow.2.circlepath"
    public static let calendar = "calendar"
    public static let calendarClock = "calendar.badge.clock"
    public static let requests = "chart.bar.fill"
    public static let traffic = "chart.xyaxis.line"
    public static let trend = "chart.line.uptrend.xyaxis"
    public static let pie = "chart.pie.fill"
    public static let waveform = "waveform"
    public static let sparkles = "sparkles"

    // MARK: Developer

    // Developer platform and storage.
    public static let workers = "bolt.fill"
    public static let pages = "macwindow"
    public static let code = "curlybraces"
    public static let codeSquare = "curlybraces.square.fill"
    public static let codeTags = "chevron.left.forwardslash.chevron.right"
    public static let terminal = "terminal.fill"
    public static let bundle = "doc.zipper"
    public static let durableObjects = "cube.fill"
    public static let ai = "brain.head.profile"
    public static let chat = "bubble.left.and.bubble.right.fill"
    public static let translate = "character.bubble.fill"
    public static let embedding = "point.3.connected.trianglepath.dotted"
    public static let hyperdrive = "bolt.horizontal.fill"
    public static let hyperdriveCircle = "bolt.horizontal.circle.fill"
    public static let scheduledTrigger = "bolt.badge.clock"
    public static let r2 = "archivebox.fill"
    public static let database = "cylinder.split.1x2.fill"
    public static let drive = "externaldrive.fill"
    public static let queue = "tray.2.fill"
    public static let table = "tablecells"
    public static let tableFill = "tablecells.fill"
    public static let cards = "rectangle.grid.1x2.fill"
    public static let columns = "rectangle.split.3x1"
    public static let rows = "list.number"
    public static let package = "shippingbox.fill"
    public static let file = "doc"
    public static let fileText = "doc.text"
    public static let fileTextFill = "doc.text.fill"
    public static let fileImage = "doc.text.image.fill"
    public static let debug = "ladybug.fill"
    public static let configuration = "gearshape.2"
    public static let customErrors = "exclamationmark.bubble"
    public static let listRectFill = "list.bullet.rectangle.fill"
    public static let auditLogs = "list.bullet.rectangle.portrait.fill"
    public static let clipboard = "list.clipboard.fill"
    public static let number = "number"
    public static let headers = "list.bullet.rectangle.portrait"
    public static let whois = "person.text.rectangle.fill"
    public static let numberSquare = "number.square.fill"
    public static let triangle = "triangle.fill"
    public static let google = "g.circle.fill"

    // MARK: Account

    // Account, app settings and empty states.
    public static let notifications = "bell.badge.fill"
    public static let notificationsOutline = "bell.badge"
    public static let noAlertPolicies = "bell.slash"
    public static let member = "person.fill"
    public static let members = "person.2"
    public static let membersFill = "person.2.fill"
    public static let person = "person.circle"
    public static let accountUnknown = "person.crop.circle.badge.questionmark"
    public static let company = "building.2.fill"
    public static let apple = "apple.logo"
    public static let billing = "creditcard.fill"
    public static let cart = "cart.fill"
    public static let theme = "paintpalette.fill"
    public static let appearance = "moon"
    public static let widgets = "rectangle.3.group"
    public static let appBadge = "app.badge.fill"
    public static let light = "sun.max.fill"
    public static let haze = "sun.haze.fill"
    public static let dark = "moon.stars.fill"
    public static let advanced = "wrench.and.screwdriver.fill"
    public static let dnsSettings = "gearshape.fill"
    public static let rules = "list.bullet.rectangle"
    public static let antenna = "antenna.radiowaves.left.and.right"
    public static let noLogs = "text.magnifyingglass"
    public static let logout = "rectangle.portrait.and.arrow.right"

    // MARK: Network tools (shared by the dashboard shortcuts and the Tools tab)

    public enum Tool {
        public static let trace = AppSymbol.antenna
        public static let dig = AppSymbol.search
        public static let httpHeaders = AppSymbol.headers
        public static let certificate = AppSymbol.certificate
        public static let propagation = AppSymbol.globeAmericas
        public static let latency = AppSymbol.timer
        public static let ipLookup = AppSymbol.location
        public static let whois = AppSymbol.whois
        public static let ipRanges = AppSymbol.ipRanges
        public static let cidr = AppSymbol.number
    }

    /// Every symbol in the table, for the availability and uniqueness tests.
    public static let all: [String] = [
        add, insert, remove, delete, edit, copy, share, importFile, favorite, favoriteSelected,
        saveToFiles, purge, refresh, sync, reset, rollback, pause, resume,
        run, moveUp, moveDown, search, filter, filterActive, more, close,
        clearText, select, reveal, conceal, externalLink, openInSafari, upgrade, documentation,
        help, addMember, removeMember, next, back, disclosure, collapse, expandCollapse,
        tabDashboard, tabDomains, tabPlatform, tabTools, settings, success, warning, error,
        paused, pending, info, offline, cloud, dnsOnly, legendDot, current,
        primary, certificateExpiring, certificateProblem, cloudflareIncident, securityAlert, attackOff, step1, step2,
        step3, step4, domain, dnsRecords, dnssec, verified, network, ipRanges, ipAccess,
        routing, redirect, redirectTarget, transform, tunnel, link, attach, location,
        locationCircle, globeAmericas, map, target, backToDomain, presets, email, emailBadge,
        emailShield, send, catchAll, inbox, upload, produce, consume, produceArrow,
        forwardCircle, upDown, upDownSquare, curve, shield, waf, managedRuleset,
        boltShield, appLock, lockShield, lock, key, access, personKey, rateLimit,
        securitySettings, scrapeShield, clientSide, flame, cpu, faceID, touchID, haptics,
        turnstile, certificate, seal, leaf, healthCheck, heartbeat, speed, cache,
        cacheRules, cacheLevel, compression, tieredCache, developmentMode, image, photo, film,
        textFormat, stopwatch, timer, clock, history, schedule, calendar, calendarClock,
        requests, traffic, trend, pie, waveform, sparkles, workers, pages,
        code, codeSquare, codeTags, terminal, bundle, durableObjects, ai, chat,
        translate, embedding, hyperdrive, hyperdriveCircle, scheduledTrigger, r2, database, drive,
        queue, table, tableFill, cards, columns, rows, package, file,
        fileText, fileTextFill, fileImage, debug, configuration, customErrors, listRectFill, auditLogs,
        clipboard, number, headers, whois, numberSquare, triangle, google, notifications,
        notificationsOutline, noAlertPolicies, member, members, membersFill, person, accountUnknown, company,
        apple, billing, cart, theme, appearance, widgets, appBadge, light, haze,
        dark, advanced, dnsSettings, rules, antenna, noLogs, logout
    ]
}

// MARK: - Feature icons

/// A feature's symbol, defined once and used everywhere that feature appears (dashboard, zone page,
/// platform hub, page headers). Color is never part of a feature icon: entry icons follow the theme color.
struct AppIcon: Equatable, Sendable {
    let symbol: String

    init(_ symbol: String) {
        self.symbol = symbol
    }

    // DNS & domains
    static let domains = AppIcon(AppSymbol.domain)
    static let dnsRecords = AppIcon(AppSymbol.dnsRecords)
    static let dnssec = AppIcon(AppSymbol.dnssec)
    static let dnsSettings = AppIcon(AppSymbol.dnsSettings)
    static let traffic = AppIcon(AppSymbol.traffic)
    static let networkSettings = AppIcon(AppSymbol.network)
    static let loadBalancing = AppIcon(AppSymbol.routing)
    static let emailRouting = AppIcon(AppSymbol.email)
    static let rules = AppIcon(AppSymbol.rules)
    static let transformRules = AppIcon(AppSymbol.transform)
    static let managedTransforms = AppIcon(AppSymbol.headers)
    static let urlNormalization = AppIcon(AppSymbol.link)
    static let redirectRules = AppIcon(AppSymbol.redirect)
    static let bulkRedirects = AppIcon(AppSymbol.redirect)
    static let tunnels = AppIcon(AppSymbol.tunnel)
    static let tunnelRoutes = AppIcon(AppSymbol.routing)
    static let registrar = AppIcon(AppSymbol.domain)
    static let customHostnames = AppIcon(AppSymbol.domain)
    static let logpush = AppIcon(AppSymbol.fileText)

    // Security
    static let securityEvents = AppIcon(AppSymbol.securityAlert)
    static let waf = AppIcon(AppSymbol.waf)
    static let managedRules = AppIcon(AppSymbol.managedRuleset)
    static let rateLimiting = AppIcon(AppSymbol.rateLimit)
    static let ipAccessRules = AppIcon(AppSymbol.ipAccess)
    static let securitySettings = AppIcon(AppSymbol.securitySettings)
    static let clientSideSecurity = AppIcon(AppSymbol.clientSide)
    static let scrapeShield = AppIcon(AppSymbol.scrapeShield)
    static let healthChecks = AppIcon(AppSymbol.healthCheck)
    static let access = AppIcon(AppSymbol.access)
    static let accessGroups = AppIcon(AppSymbol.members)
    static let identityProviders = AppIcon(AppSymbol.personKey)
    static let gatewayRules = AppIcon(AppSymbol.waf)
    static let gatewayLists = AppIcon(AppSymbol.listRectFill)
    static let turnstile = AppIcon(AppSymbol.turnstile)

    // SSL
    static let sslOverview = AppIcon(AppSymbol.lock)
    static let edgeCertificates = AppIcon(AppSymbol.certificate)
    static let originPulls = AppIcon(AppSymbol.lockShield)

    // Performance
    static let speed = AppIcon(AppSymbol.speed)
    static let caching = AppIcon(AppSymbol.cache)
    static let cacheRules = AppIcon(AppSymbol.cacheRules)

    // Developer platform
    static let workers = AppIcon(AppSymbol.workers)
    static let pages = AppIcon(AppSymbol.pages)
    static let durableObjects = AppIcon(AppSymbol.durableObjects)
    static let workersAI = AppIcon(AppSymbol.sparkles)
    static let aiGateway = AppIcon(AppSymbol.ai)
    static let snippets = AppIcon(AppSymbol.code)

    // Storage
    static let r2 = AppIcon(AppSymbol.r2)
    static let kvAndD1 = AppIcon(AppSymbol.database)
    static let queues = AppIcon(AppSymbol.queue)
    static let hyperdrive = AppIcon(AppSymbol.hyperdrive)

    // Account & app
    static let notifications = AppIcon(AppSymbol.notifications)
    static let members = AppIcon(AppSymbol.membersFill)
    static let auditLogs = AppIcon(AppSymbol.auditLogs)
    static let advanced = AppIcon(AppSymbol.advanced)
}
