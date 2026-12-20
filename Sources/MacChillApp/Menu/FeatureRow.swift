import SwiftUI

/// One MacChill feature in the menu bar panel: icon, title, one-line status,
/// optional accessory controls (pause menu, info, actions) and the switch.
/// An optional detail view sits under the title, aligned with it.
struct FeatureRow<Accessory: View, Detail: View>: View {
    let icon: String
    let title: String
    let status: String
    let statusTint: Color?
    @Binding var isOn: Bool
    let isDisabled: Bool
    let accessory: Accessory
    let detail: Detail

    init(
        icon: String,
        title: String,
        status: String,
        statusTint: Color? = nil,
        isOn: Binding<Bool>,
        isDisabled: Bool = false,
        @ViewBuilder accessory: () -> Accessory,
        @ViewBuilder detail: () -> Detail
    ) {
        self.icon = icon
        self.title = title
        self.status = status
        self.statusTint = statusTint
        self._isOn = isOn
        self.isDisabled = isDisabled
        self.accessory = accessory()
        self.detail = detail()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: icon)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .frame(width: FeatureRowMetrics.iconWidth)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.callout)
                        .lineLimit(1)
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(statusTint ?? .secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 6)
                accessory
                Toggle(title, isOn: $isOn)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(isDisabled)
            }
            detail
                .padding(.leading, FeatureRowMetrics.iconWidth + 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum FeatureRowMetrics {
    static let iconWidth: CGFloat = 20
}

extension FeatureRow where Detail == EmptyView {
    init(
        icon: String,
        title: String,
        status: String,
        statusTint: Color? = nil,
        isOn: Binding<Bool>,
        isDisabled: Bool = false,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(
            icon: icon, title: title, status: status, statusTint: statusTint,
            isOn: isOn, isDisabled: isDisabled, accessory: accessory, detail: { EmptyView() }
        )
    }
}

extension FeatureRow where Accessory == EmptyView, Detail == EmptyView {
    init(
        icon: String,
        title: String,
        status: String,
        statusTint: Color? = nil,
        isOn: Binding<Bool>,
        isDisabled: Bool = false
    ) {
        self.init(
            icon: icon, title: title, status: status, statusTint: statusTint,
            isOn: isOn, isDisabled: isDisabled, accessory: { EmptyView() }, detail: { EmptyView() }
        )
    }
}

/// The same pause menu for every feature that can be paused.
struct PauseMenu: View {
    let pausedUntil: Date?
    let isEnabled: Bool
    let onPause: (Date) -> Void
    let onResume: () -> Void

    var body: some View {
        Menu {
            if pausedUntil != nil {
                Button("Riprendi ora", action: onResume)
                Divider()
            }
            Button("Pausa 30 minuti") { onPause(Date().addingTimeInterval(30 * 60)) }
            Button("Pausa 1 ora") { onPause(Date().addingTimeInterval(60 * 60)) }
            Button("Pausa 2 ore") { onPause(Date().addingTimeInterval(2 * 60 * 60)) }
            Button("Pausa fino a domani") { onPause(Self.startOfTomorrow) }
        } label: {
            Image(systemName: pausedUntil != nil ? "pause.circle.fill" : "pause.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(!isEnabled)
        .help(helpText)
        .accessibilityLabel(helpText)
    }

    private var helpText: String {
        if let until = pausedUntil {
            return "In pausa fino alle \(MenuFormat.time(until))"
        }
        return "Metti in pausa"
    }

    static var startOfTomorrow: Date {
        Calendar.current.startOfDay(for: Date().addingTimeInterval(86_400))
    }
}

/// Small text action used for secondary commands inside the panel.
struct InlineActionButton: View {
    let title: String
    var systemImage: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if let systemImage {
                Label(title, systemImage: systemImage)
            } else {
                Text(title)
            }
        }
        .buttonStyle(.link)
        .font(.caption)
    }
}

enum MenuFormat {
    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    static func pausedUntil(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return "In pausa fino alle \(time(date))"
        }
        return "In pausa fino a domani"
    }

    static func celsius(_ value: Double) -> String {
        String(format: "%.0f °C", value.rounded())
    }

    /// Daemon durations: whole seconds, which `DurationParser` accepts as "<n>s".
    static func durationArg(until date: Date) -> String {
        "\(max(60, Int(date.timeIntervalSinceNow.rounded())))s"
    }
}
