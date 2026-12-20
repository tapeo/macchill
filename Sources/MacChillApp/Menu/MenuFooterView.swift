import AppKit
import SwiftUI

struct MenuFooterView: View {
    let sleepDisplay: () -> Void
    let openCleanup: () -> Void
    let openHistory: () -> Void
    let openLog: () -> Void
    let openSettings: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            iconButton("Spegni display", systemImage: "moon.zzz", action: sleepDisplay)
            iconButton("Pulizia cache", systemImage: "internaldrive", action: openCleanup)
            iconButton("Cronologia e report", systemImage: "clock.arrow.circlepath", action: openHistory)
            iconButton("Apri log", systemImage: "doc.text", action: openLog)
            iconButton("Impostazioni", systemImage: "gearshape", action: openSettings)
            Spacer()
            iconButton("Esci da MacChill", systemImage: "power") {
                NSApplication.shared.terminate(nil)
            }
        }
    }

    private func iconButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .frame(width: 24, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(title)
    }
}
