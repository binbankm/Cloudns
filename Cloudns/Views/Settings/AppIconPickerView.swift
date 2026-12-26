import SwiftUI

struct AppIconPickerView: View {
    @ObservedObject private var iconManager = AppIconManager.shared

    var body: some View {
        List {
            Section {
                ForEach(AppIconOption.allCases) { option in
                    Button {
                        guard iconManager.currentIcon != option else { return }
                        HapticManager.impact(.medium)
                        Task {
                            await iconManager.selectIcon(option)
                        }
                    } label: {
                        HStack(spacing: LayoutSpacing.page) {
                            Image(option.previewImageName)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 60, height: 60)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .shadow(color: Color.black.opacity(0.15), radius: 6, x: 0, y: 3)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
                                )
                                .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: LayoutSpacing.textStack) {
                                HStack(spacing: 8) {
                                    Text(option.displayName)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.primary)

                                    if iconManager.currentIcon == option {
                                        Text("Active")
                                            .capsuleBadge(.success)
                                    }
                                }

                                Text(option.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }

                            Spacer()

                            SelectionCheckmark(isSelected: iconManager.currentIcon == option)
                        }
                        .padding(.vertical, LayoutSpacing.textStack)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // One switch at a time: a second tap mid-change would race the first.
                    .disabled(iconManager.isChanging)
                    .accessibilityAddTraits(iconManager.currentIcon == option ? [.isSelected] : [])
                }
            } header: {
                Text("Select Home Screen Icon")
            } footer: {
                SectionFootnote(text: "Changes the icon displayed on your home screen and in notifications.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("App Icon")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            iconManager.syncCurrentIcon()
        }
    }
}

#Preview {
    NavigationStack {
        AppIconPickerView()
    }
}
