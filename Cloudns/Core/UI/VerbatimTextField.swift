import SwiftUI

extension TextField where Label == Text {
    /// Placeholder shown as plain text. A string literal passed to `TextField` is a
    /// `LocalizedStringKey`, and SwiftUI styles e-mail addresses in it as links (blue).
    init(verbatimPlaceholder placeholder: String, text: Binding<String>) {
        self.init(text: text, prompt: Text(verbatim: placeholder)) {
            Text(verbatim: placeholder)
        }
    }
}
