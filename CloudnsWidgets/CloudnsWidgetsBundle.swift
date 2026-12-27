import SwiftUI
import WidgetKit

// MARK: - Cloudns Widgets Bundle

/// The static widgets work on every iOS version however the app is signed. iOS 17.2 and later also get
/// a separate domain-picker widget (its own kind, see `ZonePickerWidget`); the static zone widget stays,
/// so widgets already on the Home Screen keep their configuration.
@main
public struct CloudnsWidgetsBundle: WidgetBundle {
    public init() {}

    public var body: some Widget {
        if #available(iOSApplicationExtension 17.2, *) {
            return widgetsWithPicker
        } else {
            return staticWidgets
        }
    }

    @available(iOSApplicationExtension 17.2, *)
    @WidgetBundleBuilder
    private var widgetsWithPicker: some Widget {
        staticWidgets
        ZonePickerWidget()
    }

    @WidgetBundleBuilder
    private var staticWidgets: some Widget {
        ZoneOverviewWidget()
        WorkerOverviewWidget()
        PagesOverviewWidget()
        SystemStatusWidget()
        QuickActionsWidget()
        AttentionWidget()
    }
}
