import Charts
import CryptoKit
import Foundation
import SwiftUI
import UIKit

private let captureSeconds = 60
private let diagnosticHistoryKey = "performanceDiagnostics.history.v1"

@MainActor
private enum DiagnosticIdleTimer {
    private static var activeCaptures = 0
    private static var previousSetting = false

    static func begin() {
        if activeCaptures == 0 {
            previousSetting = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
        }
        activeCaptures += 1
    }

    static func end() {
        activeCaptures -= 1
        if activeCaptures == 0 {
            UIApplication.shared.isIdleTimerDisabled = previousSetting
        }
    }
}

private enum ThermalLevel: Int, Codable, CaseIterable {
    case nominal, fair, serious, critical

    init?(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: return nil
        }
    }

    var title: String {
        switch self {
        case .nominal: "Nominal"
        case .fair: "Fair"
        case .serious: "Serious"
        case .critical: "Critical"
        }
    }
}

private struct DiagnosticSample: Codable, Identifiable {
    let second: Int
    let memoryGB: Double
    let batteryPercent: Double?
    let thermal: ThermalLevel?

    var id: Int { second }

    @MainActor
    static func capture(at second: Int) -> Self {
        let battery = SystemStats.currentBattery().level
        return Self(
            second: second,
            memoryGB: max(0, SystemStats.currentMemory().usedGB),
            batteryPercent: (0...1).contains(battery) ? Double(battery) * 100 : nil,
            thermal: ThermalLevel(ProcessInfo.processInfo.thermalState)
        )
    }
}

private struct DiagnosticSession: Codable, Identifiable {
    let id: UUID
    let started: Date
    let lowPowerMode: Bool
    let samples: [DiagnosticSample]
    let cpuMilliseconds: Double?

    var title: String {
        started.formatted(date: .abbreviated, time: .standard)
    }
}

private enum DiagnosticMetric: String, CaseIterable, Identifiable {
    case memory = "RAM"
    case battery = "Battery"
    case thermal = "Thermal"

    var id: Self { self }

    var axisTitle: String {
        switch self {
        case .memory: "Used RAM (GB)"
        case .battery: "Battery (%)"
        case .thermal: "Thermal state"
        }
    }

    func value(for sample: DiagnosticSample) -> Double? {
        switch self {
        case .memory: sample.memoryGB
        case .battery: sample.batteryPercent
        case .thermal: sample.thermal.map { Double($0.rawValue) }
        }
    }
}

struct PerformanceDiagnosticsView: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(diagnosticHistoryKey) private var storedHistory = Data()
    @State private var runID: UUID?
    @State private var samples: [DiagnosticSample] = []
    @State private var includeCPU = false
    @State private var comparison: Set<UUID> = []
    @State private var interrupted = false
    @State private var saveFailed = false

    var body: some View {
        let currentRunID = runID
        let sessions = decodeHistory(storedHistory)
        List {
            Section {
                Toggle("Include CPU test", isOn: $includeCPU)
                    .disabled(runID != nil)
                if runID != nil {
                    ProgressView(value: Double(samples.last?.second ?? 0), total: Double(captureSeconds)) {
                        Text(samples.last?.second == captureSeconds ? "Running CPU test…" : "Recording…")
                    } currentValueLabel: {
                        Text("\(samples.last?.second ?? 0)/\(captureSeconds) s")
                    }
                    Button("Cancel", role: .cancel) { stopCapture() }
                } else {
                    Button("Start 60-Second Diagnostic") {
                        interrupted = false
                        runID = UUID()
                    }
                    .disabled(scenePhase != .active)
                }
                if interrupted {
                    Text("Recording stopped because you left this screen or cpuY left the foreground. Start again to capture a full session.")
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("Keep cpuY open to record RAM, battery level, and thermal state. The optional CPU test times a fixed SHA-256 workload after recording.")
            }

            if !samples.isEmpty {
                Section("Live Readings") {
                    DiagnosticChart(series: [.init(title: "Current", samples: samples)])
                }
            }

            Section {
                if sessions.isEmpty {
                    Text("Completed diagnostics appear here.")
                        .foregroundStyle(.secondary)
                }
                ForEach(sessions) { session in
                    NavigationLink {
                        DiagnosticResults(sessions: [session])
                    } label: {
                        DiagnosticSessionLabel(session: session)
                    }
                    .disabled(runID != nil)
                }
                .onDelete { offsets in
                    delete(ids: Set(offsets.map { sessions[$0].id }))
                }
            } header: {
                Text("Saved Sessions")
            } footer: {
                Text("cpuY keeps the last 30 completed sessions on this device.")
            }

            if sessions.count >= 2 {
                Section("Compare Sessions") {
                    ForEach(sessions) { session in
                        let selected = comparison.contains(session.id)
                        Button {
                            if selected {
                                comparison.remove(session.id)
                            } else if comparison.count < 2 {
                                comparison.insert(session.id)
                            }
                        } label: {
                            HStack {
                                DiagnosticSessionLabel(session: session)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("diagnosticComparisonSession")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .disabled(comparison.count == 2 && !selected)
                    }
                    NavigationLink {
                        DiagnosticResults(sessions: sessions.filter { comparison.contains($0.id) })
                    } label: {
                        Text("Compare Selected Sessions")
                    }
                    .accessibilityIdentifier("diagnosticCompare")
                    .disabled(comparison.count != 2 || runID != nil)
                    if comparison.count < 2 {
                        Text("Select two sessions to compare.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Diagnostics")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: currentRunID) {
            guard let currentRunID else { return }
            await capture(id: currentRunID)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { interruptCapture() }
        }
        .onDisappear { interruptCapture() }
        .alert("Could Not Update History", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        }
    }

    private func delete(ids: Set<UUID>) {
        let updated = latestHistory().filter { !ids.contains($0.id) }
        if save(updated) {
            comparison.subtract(ids)
        }
    }

    private func latestHistory() -> [DiagnosticSession] {
        decodeHistory(UserDefaults.standard.data(forKey: diagnosticHistoryKey) ?? Data())
    }

    private func decodeHistory(_ data: Data) -> [DiagnosticSession] {
        (try? JSONDecoder().decode([DiagnosticSession].self, from: data)) ?? []
    }

    private func save(_ history: [DiagnosticSession]) -> Bool {
        do {
            storedHistory = try JSONEncoder().encode(history)
            return true
        } catch {
            saveFailed = true
            return false
        }
    }

    private func stopCapture() {
        runID = nil
        samples.removeAll()
    }

    /// Stops a recording the user didn't cancel, so the view can explain what happened.
    private func interruptCapture() {
        guard runID != nil else { return }
        stopCapture()
        interrupted = true
    }

    @MainActor
    private func capture(id: UUID) async {
        guard runID == id, scenePhase == .active, !Task.isCancelled else { return }
        DiagnosticIdleTimer.begin()
        defer { DiagnosticIdleTimer.end() }

        let started = Date()
        let lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        let runCPU = includeCPU
        let clock = ContinuousClock()
        let start = clock.now

        do {
            for second in stride(from: 0, through: captureSeconds, by: 2) {
                try await clock.sleep(until: start.advanced(by: .seconds(second)), tolerance: .milliseconds(50))
                try Task.checkCancellation()
                guard runID == id, scenePhase == .active else { return }
                samples.append(DiagnosticSample.capture(at: second))
            }
            let cpuMilliseconds = runCPU ? try await Self.runCPUTest() : nil
            try Task.checkCancellation()
            guard runID == id, scenePhase == .active else { return }
            let session = DiagnosticSession(
                id: id, started: started, lowPowerMode: lowPowerMode,
                samples: samples, cpuMilliseconds: cpuMilliseconds
            )
            let history = Array(([session] + latestHistory()).prefix(30))
            if save(history) {
                comparison.formIntersection(history.map(\.id))
            }
            stopCapture()
        } catch {
            if runID == id { interruptCapture() }
        }
    }

    private nonisolated static func runCPUTest() async throws -> Double {
        let worker = Task.detached(priority: .userInitiated) {
            let block = Data(repeating: 0xA5, count: 1_048_576)
            let clock = ContinuousClock()
            let start = clock.now
            var hasher = SHA256()
            for _ in 0..<256 {
                try Task.checkCancellation()
                hasher.update(data: block)
            }
            let digest = hasher.finalize()
            let elapsed = start.duration(to: clock.now).components
            return withExtendedLifetime(digest) {
                Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
            }
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }
}

private struct DiagnosticSessionLabel: View {
    let session: DiagnosticSession

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(session.title)
            Text(session.lowPowerMode ? "Started in Low Power Mode" : "Started in standard power mode")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct DiagnosticResults: View {
    let sessions: [DiagnosticSession]

    var body: some View {
        List {
            Section("Readings") {
                DiagnosticChart(series: sessions.enumerated().map { index, session in
                    .init(title: sessions.count == 1 ? "Session" : (index == 0 ? "A" : "B"), samples: session.samples)
                })
            }
            ForEach(Array(sessions.enumerated()), id: \.element.id) { index, session in
                Section(sessions.count == 1 ? "Summary" : (index == 0 ? "Session A" : "Session B")) {
                    DiagnosticSessionLabel(session: session)
                    if let peak = session.samples.map(\.memoryGB).max() {
                        LabeledContent("Peak Used RAM", value: "\(peak.formatted(.number.precision(.fractionLength(2)))) GB")
                    }
                    if let first = session.samples.first?.thermal {
                        LabeledContent("Initial Thermal State", value: first.title)
                        if let changed = session.samples.first(where: { $0.thermal != nil && $0.thermal != first }),
                           let state = changed.thermal {
                            LabeledContent("First Thermal Change", value: "\(state.title) after \(changed.second) s")
                        }
                    }
                    if let peakThermal = session.samples.compactMap(\.thermal).max(by: { $0.rawValue < $1.rawValue }) {
                        LabeledContent("Peak Thermal State", value: peakThermal.title)
                    }
                    if let battery = session.samples.first?.batteryPercent, let end = session.samples.last?.batteryPercent {
                        LabeledContent("Battery Level", value: "\(Int(battery.rounded()))% → \(Int(end.rounded()))%")
                    }
                    if let cpu = session.cpuMilliseconds {
                        LabeledContent("CPU Test", value: "\(cpu.formatted(.number.precision(.fractionLength(1)))) ms")
                    } else {
                        LabeledContent("CPU Test", value: "Skipped")
                    }
                }
            }
        }
        .navigationTitle(sessions.count == 1 ? "Session" : "Comparison")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct DiagnosticChart: View {
    struct Series: Identifiable {
        let title: String
        let samples: [DiagnosticSample]

        var id: String { title }
    }

    @State private var metric: DiagnosticMetric = .memory
    let series: [Series]

    var body: some View {
        Picker("Reading", selection: $metric) {
            ForEach(DiagnosticMetric.allCases) { metric in
                Text(metric.rawValue).tag(metric)
            }
        }
        .pickerStyle(.segmented)

        if series.contains(where: { $0.samples.contains { metric.value(for: $0) != nil } }) {
            Chart(series) { line in
                ForEach(line.samples) { sample in
                    if let value = metric.value(for: sample) {
                        LineMark(
                            x: .value("Elapsed seconds", sample.second),
                            y: .value(metric.axisTitle, value),
                            series: .value("Session", line.title)
                        )
                        .foregroundStyle(by: .value("Session", line.title))
                        .symbol(by: .value("Session", line.title))
                        .interpolationMethod(metric == .memory ? .linear : .stepEnd)
                    }
                }
            }
            .chartXScale(domain: 0...captureSeconds)
            .chartXAxisLabel("Elapsed seconds")
            .chartYAxis {
                if metric == .thermal {
                    AxisMarks(values: ThermalLevel.allCases.map { Double($0.rawValue) }) { value in
                        AxisGridLine()
                        if let number = value.as(Double.self), let level = ThermalLevel(rawValue: Int(number)) {
                            AxisValueLabel { Text(level.title) }
                        }
                    }
                } else {
                    AxisMarks()
                }
            }
            .chartYScale(domain: yDomain)
            .chartLegend(series.count > 1 ? .visible : .hidden)
            .frame(height: 180)
            .accessibilityLabel(metric.axisTitle)
        } else {
            Text("No readings available.")
                .foregroundStyle(.secondary)
        }
    }

    private var yDomain: ClosedRange<Double> {
        switch metric {
        case .memory: 0...max(1, ceil(series.flatMap(\.samples).map(\.memoryGB).max() ?? 0))
        case .battery: 0...100
        case .thermal: 0...3
        }
    }
}
