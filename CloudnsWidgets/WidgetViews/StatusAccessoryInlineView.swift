import SwiftUI
import WidgetKit

// MARK: - StatusAccessoryInlineView

public struct StatusAccessoryInlineView: View {
    let snapshot: CFStatusWidgetSnapshot

    public init(snapshot: CFStatusWidgetSnapshot) {
        self.snapshot = snapshot
    }

    public var body: some View {
        HStack(spacing: DesignTokens.Spacing.xs) {
            Image(systemName: snapshot.isOperational ? AppSymbol.success : AppSymbol.warning)
                .widgetAccentable()
            if snapshot.isOperational {
                Text("Cloudflare: All Normal", bundle: .widgetResources)
            } else {
                Text(snapshot.description)
            }
        }
        .widgetTextSizeLimit()
        .widgetURL(URL(string: "cloudns://tools/status"))
    }
}
