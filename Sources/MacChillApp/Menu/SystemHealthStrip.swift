import Foundation
import SwiftUI

import MacChillMonitorCore

/// One row of compact tiles. Colour appears only when a value needs attention;
/// temperature lives in the header.
struct SystemHealthStrip: View {
    @Environment(Monitor.self) private var monitor

    let sample: Sample

    var body: some View {
        HStack(spacing: 6) {
            tile(
                label: "CPU",
                value: String(format: "%.0f%%", sample.systemCPUPercent),
                level: sample.systemCPUPercent > monitor.settings.settings.systemCPUThreshold ? .elevated : .normal,
                help: "Uso CPU complessivo"
            )
            tile(
                label: "Memoria",
                value: sample.memoryPressure.menuTitle,
                level: sample.memoryPressure.healthLevel,
                help: "Pressione sulla memoria"
            )
            tile(
                label: "Swap",
                value: swapText,
                level: sample.swapRatio > monitor.settings.settings.swapRatioThreshold ? .elevated : .normal,
                help: "Swap in uso"
            )
            tile(
                label: "Disco",
                value: String(format: "%.0f GB", sample.diskAvailableGB),
                level: sample.isDiskLow(thresholdGB: monitor.settings.settings.diskFreeGBThreshold) ? .elevated : .normal,
                help: "Spazio libero sul disco"
            )
        }
    }

    private var swapText: String {
        if sample.swapUsedBytes < 1_048_576 {
            return "0 MB"
        }
        return ByteCountFormatter.string(fromByteCount: Int64(sample.swapUsedBytes), countStyle: .memory)
    }

    private func tile(label: String, value: String, level: HealthLevel, help: String) -> some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.callout.monospacedDigit().weight(.medium))
                .foregroundStyle(level == .normal ? Color.primary : level.color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .background(
            level == .normal ? AnyShapeStyle(.quaternary.opacity(0.45)) : AnyShapeStyle(level.color.opacity(0.14)),
            in: RoundedRectangle(cornerRadius: 6)
        )
        .help(help)
        .accessibilityElement(children: .combine)
    }
}

extension MemoryPressureLevel {
    var menuTitle: String {
        switch self {
        case .normal:
            return "OK"
        case .warning:
            return "Alta"
        case .critical:
            return "Critica"
        }
    }
}

extension ThermalLevel {
    var menuTitle: String {
        switch self {
        case .nominal:
            return "Normale"
        case .fair:
            return "Discreta"
        case .serious:
            return "Elevata"
        case .critical:
            return "Critica"
        }
    }
}
