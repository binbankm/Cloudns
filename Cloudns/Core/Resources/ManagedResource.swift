import Foundation
import SwiftUI

// MARK: - Managed resource lists

//
// Many Cloudflare objects are a flat list with a handful of editable fields (Workers routes, alert
// webhooks, Logpush jobs, Access groups, Gateway lists, tunnel routes …). Instead of one hand-written
// list + editor per object, each one is described by a `ResourceSpec` and shown by the shared
// `ResourceListView` / `ResourceEditorSheet`. The spec only holds data and closures, so the payload
// logic (`ResourceDraft`) is unit-tested without any view.

/// A value choice for a `.choice` field.
struct ResourceChoice: Identifiable, Hashable, Sendable {
    let value: String
    /// Localized key, or a verbatim value (script names, dataset ids) when `isVerbatim`.
    let title: String
    var isVerbatim = false

    var id: String { value }

    var label: Text {
        isVerbatim ? Text(verbatim: title) : Text(LocalizedStringKey(title))
    }
}

/// One editable field of a resource. `path` may be dotted (`config.cert_id`) for nested objects.
struct ResourceField: Identifiable {
    enum Kind: Sendable, Equatable {
        /// Single-line text. `technical` = monospaced, no autocapitalisation.
        case text(technical: Bool)
        /// Multi-line text such as a PEM certificate.
        case multiline
        /// A JSON value edited as text (Access rules, IdP config, Logpush output options).
        /// Invalid JSON is left out of the body; the editor shows the field so it can be fixed.
        case json
        /// Comma- or newline-separated values sent as a JSON string array.
        case list
        case toggle
        /// Fixed values, or values loaded at runtime (`ResourceSpec.loadChoices`) when empty.
        case choice([ResourceChoice])
        case number
        /// Sent only when not empty and never read back (private keys, secrets).
        case secret
    }

    let path: String
    let title: LocalizedStringKey
    let kind: Kind
    var prompt = ""
    var isRequired = false
    /// `false` for fields Cloudflare does not let you change after creation.
    var isEditableAfterCreate = true
    var footnote: LocalizedStringKey?
    /// Value used for a new resource.
    var defaultValue: ResourceValue?
    /// Sent on update when a previously non-empty field is cleared, for APIs where omitting
    /// the key keeps the old value (PATCH, and PUTs that merge). The value is per-API:
    /// `.null`, `.string("")`, `.array([])` … `nil` (default) omits the key, which is also
    /// what create and an untouched empty field do. Never set this on a `.secret` field:
    /// empty there means "keep the stored secret".
    var clearedValue: JSONValue?

    var id: String { path }
}

/// A field value in the editor.
enum ResourceValue: Equatable, Sendable {
    case text(String)
    case bool(Bool)

    var text: String {
        if case .text(let value) = self { return value }
        return ""
    }

    var bool: Bool {
        if case .bool(let value) = self { return value }
        return false
    }
}

/// The API calls behind one resource list. `nil` closures hide the matching action.
struct ResourceAPI: Sendable {
    var list: @Sendable () async throws -> [JSONValue]
    var create: (@Sendable (JSONValue) async throws -> Void)?
    var update: (@Sendable (_ id: String, _ body: JSONValue) async throws -> Void)?
    var delete: (@Sendable (_ id: String) async throws -> Void)?
}

/// Everything the shared list and editor need to show and edit one kind of Cloudflare object.
struct ResourceSpec {
    let title: LocalizedStringKey
    /// Shown in "Add …", "Edit …" and the delete confirmation.
    let itemTitle: LocalizedStringKey
    let icon: String
    var hintSummary: LocalizedStringKey?
    var hintDetail: LocalizedStringKey?
    var docsURL: URL?
    /// Orange notice above the list (usage-based billing, add-on required …).
    var notice: LocalizedStringKey?
    var emptyTitle: LocalizedStringKey = "Nothing Here Yet"
    var emptyDescription: LocalizedStringKey?
    var fields: [ResourceField] = []
    /// Key of the identifier in each item.
    var idPath = "id"
    var rowTitle: (JSONValue) -> String
    var rowSubtitle: (JSONValue) -> String? = { _ in nil }
    /// Read-only "label — value" pairs shown when a non-editable item is opened.
    var detailRows: (JSONValue) -> [(String, String)] = { _ in [] }
    /// Loads runtime values for `.choice([])` fields, keyed by field path.
    var loadChoices: (@Sendable () async throws -> [String: [ResourceChoice]])?
    /// Fields merged into every create/update body (fixed values the editor does not show).
    var fixedBody: [String: JSONValue] = [:]
    /// Update sends only changed fields (PATCH) instead of the full field set (PUT).
    var updateSendsChangesOnly = false
    let api: ResourceAPI

    var canCreate: Bool { api.create != nil && !fields.isEmpty }
    var canEdit: Bool { api.update != nil && !fields.isEmpty }
    var canDelete: Bool { api.delete != nil }

    /// Search over what the row and its detail sheet show (title, subtitle, detail values),
    /// so a query that matches anything visible finds the item. Empty query matches all.
    func matches(_ item: JSONValue, query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        var texts = [rowTitle(item)]
        if let subtitle = rowSubtitle(item) { texts.append(subtitle) }
        texts.append(contentsOf: detailRows(item).map(\.1))
        return texts.contains { $0.localizedStandardContains(query) }
    }
}

// MARK: - Draft

/// The editor's values for one resource and the JSON body built from them.
struct ResourceDraft: Equatable, Sendable {
    var values: [String: ResourceValue]
    private let original: [String: ResourceValue]

    /// A new resource (`item == nil`) starts from the field defaults; an existing one from its JSON.
    init(fields: [ResourceField], item: JSONValue?) {
        var values: [String: ResourceValue] = [:]
        for field in fields {
            if let item {
                values[field.path] = Self.read(field, from: item)
            } else {
                values[field.path] = field.defaultValue ?? Self.emptyValue(for: field.kind)
            }
        }
        self.values = values
        original = item == nil ? [:] : values
    }

    subscript(path: String) -> ResourceValue {
        get { values[path] ?? .text("") }
        set { values[path] = newValue }
    }

    /// Required fields that are still empty.
    func missingFields(_ fields: [ResourceField], isNew: Bool) -> [ResourceField] {
        fields.filter { field in
            guard field.isRequired, isNew || field.isEditableAfterCreate else { return false }
            if case .toggle = field.kind { return false }
            return self[field.path].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// Fields whose non-empty text cannot be encoded (invalid JSON / number).
    /// `body` would silently omit them, so saving must refuse instead.
    func invalidFields(_ fields: [ResourceField], isNew: Bool) -> [ResourceField] {
        fields.filter { field in
            guard isNew || field.isEditableAfterCreate else { return false }
            let text = self[field.path].text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return false }
            switch field.kind {
            case .json:
                return (try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))) == nil
            case .number:
                return Double(text) == nil
            default:
                return false
            }
        }
    }

    /// The JSON body. `changesOnly` keeps only fields whose value differs from the loaded item.
    func body(_ fields: [ResourceField], isNew: Bool, fixed: [String: JSONValue] = [:], changesOnly: Bool = false) -> JSONValue {
        var object: [String: JSONValue] = fixed
        for field in fields {
            if !isNew, !field.isEditableAfterCreate { continue }
            let value = self[field.path]
            if changesOnly, !isNew, original[field.path] == value { continue }
            guard let json = Self.encode(value, kind: field.kind) else {
                // An emptied field encodes to nothing; without an explicit cleared value the
                // key would be omitted and the server would keep the old value while the
                // editor reports success. Only a field that actually held a value counts:
                // create and untouched-empty stay omitted.
                if !isNew, let cleared = field.clearedValue,
                   let before = original[field.path],
                   !before.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   value.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Self.set(cleared, at: field.path.split(separator: ".").map(String.init), in: &object)
                }
                continue
            }
            Self.set(json, at: field.path.split(separator: ".").map(String.init), in: &object)
        }
        return .object(object)
    }

    // MARK: Reading and encoding

    static func emptyValue(for kind: ResourceField.Kind) -> ResourceValue {
        switch kind {
        case .toggle: return .bool(false)
        case .choice(let choices): return .text(choices.first?.value ?? "")
        default: return .text("")
        }
    }

    static func read(_ field: ResourceField, from item: JSONValue) -> ResourceValue {
        let raw = value(at: field.path, in: item)
        switch field.kind {
        case .toggle:
            return .bool(raw?.boolValue ?? false)
        case .secret:
            return .text("")
        case .list:
            let items = raw?.arrayValue?.compactMap(\.stringValue) ?? []
            return .text(items.joined(separator: ", "))
        case .json:
            guard let raw, raw != .null,
                  let data = try? JSONSerialization.data(
                      withJSONObject: raw.foundationObject, options: [.prettyPrinted, .sortedKeys]
                  ),
                  let text = String(data: data, encoding: .utf8) else { return .text("") }
            return .text(text)
        default:
            guard let raw, raw != .null else { return .text("") }
            return .text(raw.displayText)
        }
    }

    /// `nil` = leave the field out of the body.
    static func encode(_ value: ResourceValue, kind: ResourceField.Kind) -> JSONValue? {
        switch kind {
        case .toggle:
            return .bool(value.bool)
        case .number:
            return Double(value.text.trimmingCharacters(in: .whitespaces)).map(JSONValue.number)
        case .list:
            let items = value.text
                .split(whereSeparator: { $0 == "," || $0 == "\n" })
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            return .array(items.map(JSONValue.string))
        case .secret, .choice:
            let text = value.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : .string(text)
        case .multiline:
            let text = value.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : .string(text + "\n")
        case .json:
            let text = value.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, let data = text.data(using: .utf8),
                  let parsed = try? JSONDecoder().decode(JSONValue.self, from: data) else { return nil }
            return parsed
        case .text:
            let text = value.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : .string(text)
        }
    }

    static func value(at path: String, in item: JSONValue) -> JSONValue? {
        path.split(separator: ".").reduce(Optional(item)) { current, key in current?[String(key)] }
    }

    private static func set(_ value: JSONValue, at keys: [String], in object: inout [String: JSONValue]) {
        guard let first = keys.first else { return }
        if keys.count == 1 {
            object[first] = value
            return
        }
        var child = object[first]?.objectValue ?? [:]
        set(value, at: Array(keys.dropFirst()), in: &child)
        object[first] = .object(child)
    }
}

// MARK: - Item helpers

extension JSONValue {
    /// String at a dotted path, `nil` when missing or empty.
    func text(at path: String) -> String? {
        guard let value = ResourceDraft.value(at: path, in: self), value != .null else { return nil }
        let text = value.stringValue ?? value.displayText
        return text.isEmpty ? nil : text
    }
}
