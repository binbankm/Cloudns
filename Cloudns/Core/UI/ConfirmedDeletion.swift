import SwiftUI

// MARK: - Confirmed deletion

//
// One shared rule for every destructive list action in the app:
// 1. A swipe or menu action only *asks* for deletion; the list's data is not touched.
// 2. Cancelling the confirmation changes nothing.
// 3. After the user confirms, the API call runs first and the item is removed only when it succeeds.
//    On failure the list is left exactly as it was and the error is reported.

/// Swipe action that only requests a deletion (the caller shows a confirmation dialog).
///
/// It deliberately has no `.destructive` role. With that role SwiftUI's `List` animates the
/// row away as soon as the button is tapped, assuming the data source already deleted it.
/// When the confirmation is then cancelled, nothing was removed from the data, so the row
/// stays hidden until the screen is rebuilt (the bug seen in the DNS records list).
struct ConfirmDeleteSwipeButton: View {
    private let title: LocalizedStringKey
    private let systemImage: String
    private let action: () -> Void

    init(_ title: LocalizedStringKey = "Delete", systemImage: String = AppSymbol.delete, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
        }
        .tint(StatusTone.error.fillColor)
        .accessibilityIdentifier("swipe-delete")
    }
}

/// The item waiting for a delete confirmation. Holding it never mutates the list.
struct PendingDeletion<Item> {
    private(set) var item: Item?

    var isPresented: Bool {
        get { item != nil }
        set { if !newValue { item = nil } }
    }

    mutating func request(_ item: Item) {
        self.item = item
    }

    mutating func cancel() {
        item = nil
    }

    /// Returns the pending item and clears it.
    mutating func confirm() -> Item? {
        defer { item = nil }
        return item
    }
}

enum ConfirmedRemoval {
    /// Runs `operation` (the API call) first and removes the matching elements only after it
    /// succeeds. If it throws, the array is untouched and the error is rethrown.
    /// - Returns: The number of removed elements.
    @MainActor
    @discardableResult
    static func remove<Root: AnyObject, Element>(
        from root: Root,
        _ keyPath: ReferenceWritableKeyPath<Root, [Element]>,
        where shouldRemove: (Element) -> Bool,
        operation: () async throws -> Void
    ) async throws -> Int {
        try await operation()
        let before = root[keyPath: keyPath].count
        root[keyPath: keyPath].removeAll(where: shouldRemove)
        return before - root[keyPath: keyPath].count
    }
}
