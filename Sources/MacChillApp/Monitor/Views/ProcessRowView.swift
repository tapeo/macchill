import AppKit
import Foundation
import SwiftUI

import MacChillMonitorCore

struct ProcessRowView: View {
    @Environment(Monitor.self) private var monitor

    let group: ProcessGroup
    let known: KnownItem?

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            icon
            nameColumn
            Spacer(minLength: 8)
            Text(String(format: "%.0f%%", group.cpuPercent))
                .font(.callout.monospacedDigit())
                .foregroundStyle(cpuColor)
                .frame(minWidth: 40, alignment: .trailing)
            actions
        }
        .padding(.vertical, 2)
    }

    private var nameColumn: some View {
        let parts = Self.splitName(group.displayName)
        return VStack(alignment: .leading, spacing: 1) {
            Text(parts.name)
                .font(.callout)
                .lineLimit(1)
            if let subtitle = known?.title ?? parts.qualifier {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .help(known?.explanation ?? group.displayName)
    }

    /// "Aside Helper (Renderer)" → name "Aside Helper", qualifier "Renderer",
    /// so the name stays readable instead of being cut mid-word.
    static func splitName(_ displayName: String) -> (name: String, qualifier: String?) {
        guard displayName.hasSuffix(")"),
              let open = displayName.range(of: " (", options: .backwards) else {
            return (displayName, nil)
        }
        let name = String(displayName[..<open.lowerBound])
        let qualifier = String(displayName[open.upperBound..<displayName.index(before: displayName.endIndex)])
        guard !name.isEmpty, !qualifier.isEmpty else {
            return (displayName, nil)
        }
        return (name, qualifier)
    }

    private var cpuColor: Color {
        if group.cpuPercent >= monitor.settings.settings.processCPUThreshold {
            return .orange
        }
        return .secondary
    }

    private var actions: some View {
        Menu {
            if !knownSafeToStop {
                Text("Meglio aspettare")
                Divider()
            }
            Button("Sospendi") { monitor.action(.suspend, on: group) }
            Button("Chiudi") { monitor.action(.quit, on: group) }
            Divider()
            Button("Ignora per 1 ora") { monitor.ignoreGroup(group) }
        } label: {
            Image(systemName: "ellipsis.circle")
                .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Azioni")
        .accessibilityLabel("Azioni per \(group.displayName)")
    }

    private var knownSafeToStop: Bool {
        guard let known else {
            return true
        }
        return known.safeToStop
    }

    private var icon: some View {
        Group {
            if let app = NSRunningApplication(processIdentifier: group.members.first?.identity.pid ?? 0),
               let image = app.icon {
                Image(nsImage: image)
                    .resizable()
                    .frame(width: 18, height: 18)
            } else {
                Image(systemName: "gearshape")
                    .frame(width: 18, height: 18)
            }
        }
    }
}
