import Combine
import Foundation
import SwiftUI

// MARK: - AppTab Definition

public enum AppTab: Int, CaseIterable, Sendable {
    case dashboard = 0
    case domains = 1
    case developer = 2
    case tools = 3
    case settings = 4
}

// MARK: - DeepLinkDestination

public enum DeepLinkDestination: Identifiable, Equatable, Sendable {
    case zone(id: String)
    case worker(id: String)
    case pages(id: String)
    case dig
    case trace
    case status
    case ipranges

    public var id: String {
        switch self {
        case .zone(let id): return "zone_\(id)"
        case .worker(let id): return "worker_\(id)"
        case .pages(let id): return "pages_\(id)"
        case .dig: return "dig"
        case .trace: return "trace"
        case .status: return "status"
        case .ipranges: return "ipranges"
        }
    }
}

// MARK: - DeepLinkRouter

@MainActor
public final class DeepLinkRouter: ObservableObject {
    public static let shared = DeepLinkRouter()

    @Published public var activeDestination: DeepLinkDestination?

    /// The last id a link carried that was not a real resource id (for tests and diagnostics).
    public private(set) var lastUnusableLinkId: String?

    private init() {}

    public func handle(url: URL, currentTab: Binding<AppTab>) {
        guard url.scheme == "cloudns" else { return }
        HapticManager.selection()

        let host = (url.host ?? "").lowercased()
        let pathComponents = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        let targetId = pathComponents.first

        var newDestination: DeepLinkDestination?

        if host == "tools" {
            currentTab.wrappedValue = .tools
            let toolName = pathComponents.first?.lowercased() ?? ""
            switch toolName {
            case "dig": newDestination = .dig
            case "trace": newDestination = .trace
            case "status": newDestination = .status
            case "ipranges": newDestination = .ipranges
            default: break
            }
        } else if host == "zone" || host == "zones" {
            if let id = targetId, WidgetIdentifier.isUsable(id) {
                newDestination = .zone(id: id)
            } else {
                currentTab.wrappedValue = .domains
                reportUnusableLink(targetId)
            }
        } else if host == "worker" || host == "workers" {
            if let id = targetId, WidgetIdentifier.isUsable(id) {
                newDestination = .worker(id: id)
            } else {
                currentTab.wrappedValue = .developer
                reportUnusableLink(targetId)
            }
        } else if host == "pages" || host == "page" {
            if let id = targetId, WidgetIdentifier.isUsable(id) {
                newDestination = .pages(id: id)
            } else {
                currentTab.wrappedValue = .developer
                reportUnusableLink(targetId)
            }
        } else if host == "developer" {
            // Widgets link to cloudns://developer/workers/<id> and cloudns://developer/pages/<id>
            let section = pathComponents.first?.lowercased() ?? ""
            let sectionId = pathComponents.count > 1 ? pathComponents[1] : nil
            if let id = sectionId, WidgetIdentifier.isUsable(id) {
                switch section {
                case "workers", "worker": newDestination = .worker(id: id)
                case "pages", "page": newDestination = .pages(id: id)
                default: currentTab.wrappedValue = .developer
                }
            } else {
                currentTab.wrappedValue = .developer
                reportUnusableLink(sectionId)
            }
        } else if host == "status" {
            newDestination = .status
        } else if host == "dig" {
            newDestination = .dig
        } else if host == "trace" {
            newDestination = .trace
        } else if host == "ipranges" {
            newDestination = .ipranges
        }

        if let dest = newDestination {
            self.activeDestination = dest
        }
    }

    /// A link that names a sample or malformed id (e.g. a widget still showing its placeholder) opens
    /// the matching list with a note instead of sending that id to Cloudflare.
    private func reportUnusableLink(_ id: String?) {
        guard let id, !id.isEmpty else { return }
        lastUnusableLinkId = id
        ToastManager.shared.show("This link doesn't point to a real item. Choose it from the list instead.", duration: 3)
    }

    public func handle(url: URL, currentTab: Binding<Int>) {
        let binding = Binding<AppTab>(
            get: { AppTab(rawValue: currentTab.wrappedValue) ?? .dashboard },
            set: { currentTab.wrappedValue = $0.rawValue }
        )
        handle(url: url, currentTab: binding)
    }
}
