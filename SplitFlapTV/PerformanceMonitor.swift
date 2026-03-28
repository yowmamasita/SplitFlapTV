import SwiftUI
import QuartzCore

// MARK: - Benchmark Report Types

struct BenchmarkPhaseResult: Codable {
    let name: String
    let durationSeconds: Double
    let avgFPS: Double
    let minFPS: Double
    let p5FPS: Double
    let p50FrameTimeMs: Double
    let p95FrameTimeMs: Double
    let p99FrameTimeMs: Double
    let droppedFrames: Int
    let avgCPU: Double
    let peakCPU: Double
    let peakMemoryMB: Double
    let frameTimeBuckets: [String: Int]
}

struct BenchmarkReport: Codable {
    let timestamp: String
    let totalDurationSeconds: Double
    let thermalState: String
    let phases: [BenchmarkPhaseResult]
    let overall: BenchmarkPhaseResult

    func asJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(self) else { return "{}" }
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}

// MARK: - Performance Monitor

/// Tracks real-time rendering performance using CADisplayLink.
/// Measures FPS, dropped frames, CPU usage, and memory footprint.
/// Supports phased benchmark collection with detailed per-phase metrics.
@Observable @MainActor
final class PerformanceMonitor {
    var fps: Double = 0
    var totalDroppedFrames: Int = 0
    var cpuUsage: Double = 0
    var memoryMB: Double = 0
    var minFPS: Double = .infinity
    var sampleCount: Int = 0
    var baselineScore: String = "Collecting\u{2026}"
    var currentPhaseName: String = ""
    var peakMemoryMB: Double = 0

    @ObservationIgnored private var displayLink: CADisplayLink?
    @ObservationIgnored private var lastTimestamp: CFTimeInterval = 0
    @ObservationIgnored private var frameCount: Int = 0
    @ObservationIgnored private var accumulatedTime: CFTimeInterval = 0
    @ObservationIgnored private var fpsHistory: [Double] = []
    @ObservationIgnored private var logLines: [String] = []
    @ObservationIgnored private let targetFrameDuration: CFTimeInterval = 1.0 / 60.0

    // Benchmark phase tracking
    @ObservationIgnored private var completedPhases: [PhaseData] = []
    @ObservationIgnored private var activePhase: PhaseData?
    @ObservationIgnored private var benchmarkStartTime: CFTimeInterval = 0

    private struct PhaseData {
        let name: String
        var fpsSamples: [Double] = []
        var cpuSamples: [Double] = []
        var memorySamples: [Double] = []
        var phaseDroppedFrames: Int = 0
        var frameTimes: [Double] = [] // milliseconds
        let startTime: CFTimeInterval
        var endTime: CFTimeInterval?
    }

    nonisolated func start() {
        let link = CADisplayLink(target: DisplayLinkProxy(monitor: self),
                                 selector: #selector(DisplayLinkProxy.tick(_:)))
        link.add(to: .main, forMode: .common)
        MainActor.assumeIsolated {
            displayLink = link
        }
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
    }

    /// Called from the display link proxy on the main thread.
    nonisolated func handleTick(_ link: CADisplayLink) {
        MainActor.assumeIsolated {
            processTick(link)
        }
    }

    // MARK: - Phase Management

    func beginPhase(_ name: String) {
        endPhase()
        activePhase = PhaseData(name: name, startTime: CACurrentMediaTime())
        currentPhaseName = name
        if benchmarkStartTime == 0 {
            benchmarkStartTime = CACurrentMediaTime()
        }
    }

    func endPhase() {
        guard var phase = activePhase else { return }
        phase.endTime = CACurrentMediaTime()
        completedPhases.append(phase)
        activePhase = nil
    }

    func resetBenchmark() {
        completedPhases.removeAll()
        activePhase = nil
        benchmarkStartTime = 0
        peakMemoryMB = 0
        currentPhaseName = ""
    }

    // MARK: - Tick Processing

    private func processTick(_ link: CADisplayLink) {
        let timestamp = link.timestamp
        guard lastTimestamp > 0 else {
            lastTimestamp = timestamp
            return
        }

        let elapsed = timestamp - lastTimestamp
        lastTimestamp = timestamp
        frameCount += 1
        accumulatedTime += elapsed

        // Track individual frame time for active benchmark phase
        if activePhase != nil {
            activePhase!.frameTimes.append(elapsed * 1000)
        }

        // Detect dropped frames (frame took longer than 1.5x target)
        if elapsed > targetFrameDuration * 1.5 {
            let missed = Int((elapsed / targetFrameDuration).rounded()) - 1
            totalDroppedFrames += missed
            if activePhase != nil {
                activePhase!.phaseDroppedFrames += missed
            }
        }

        // Update metrics every ~0.5 seconds
        if accumulatedTime >= 0.5 {
            let currentFPS = Double(frameCount) / accumulatedTime
            fps = currentFPS
            fpsHistory.append(currentFPS)

            if sampleCount > 2 {
                minFPS = min(minFPS, currentFPS)
            }

            cpuUsage = Self.processCPUUsage()
            memoryMB = Self.processMemoryMB()
            peakMemoryMB = max(peakMemoryMB, memoryMB)

            // Record per-phase aggregate samples
            if activePhase != nil {
                activePhase!.fpsSamples.append(currentFPS)
                activePhase!.cpuSamples.append(cpuUsage)
                activePhase!.memorySamples.append(memoryMB)
            }

            let line = "[PERF] t=\(sampleCount) fps=\(String(format: "%.1f", currentFPS)) drops=\(totalDroppedFrames) cpu=\(String(format: "%.1f", cpuUsage)) mem=\(String(format: "%.0f", memoryMB))MB"
            logLines.append(line)

            frameCount = 0
            accumulatedTime = 0
            sampleCount += 1

            if sampleCount == 60 {
                generateBaseline()
            }
        }
    }

    private func generateBaseline() {
        let trimmed = fpsHistory.dropFirst(4)
        guard !trimmed.isEmpty else { return }
        let avgFPS = trimmed.reduce(0, +) / Double(trimmed.count)
        let p1FPS = trimmed.sorted().first ?? 0
        baselineScore = String(
            format: "Avg: %.1f FPS | P1 low: %.1f | Drops: %d | CPU: %.0f%% | Mem: %.0fMB",
            avgFPS, p1FPS, totalDroppedFrames, cpuUsage, memoryMB
        )
        writePerfLog()
    }

    private func writePerfLog() {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let url = docs.appendingPathComponent("perf_log.txt")
        var content = logLines.joined(separator: "\n")
        content += "\n\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\n"
        content += "  PERFORMANCE BASELINE\n"
        content += "  \(baselineScore)\n"
        content += "\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\u{2550}\n"
        try? content.write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: - Benchmark Report Generation

    var thermalState: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }

    func generateReport() -> BenchmarkReport {
        endPhase()

        let phaseResults = completedPhases.map { buildPhaseResult(from: $0) }

        let allFPS = completedPhases.flatMap(\.fpsSamples)
        let allCPU = completedPhases.flatMap(\.cpuSamples)
        let allFrameTimes = completedPhases.flatMap(\.frameTimes)
        let totalDrops = completedPhases.reduce(0) { $0 + $1.phaseDroppedFrames }
        let totalDuration = CACurrentMediaTime() - benchmarkStartTime

        let overall = BenchmarkPhaseResult(
            name: "Overall",
            durationSeconds: totalDuration,
            avgFPS: allFPS.isEmpty ? 0 : allFPS.reduce(0, +) / Double(allFPS.count),
            minFPS: allFPS.min() ?? 0,
            p5FPS: percentile(allFPS.sorted(), 0.05),
            p50FrameTimeMs: percentile(allFrameTimes.sorted(), 0.50),
            p95FrameTimeMs: percentile(allFrameTimes.sorted(), 0.95),
            p99FrameTimeMs: percentile(allFrameTimes.sorted(), 0.99),
            droppedFrames: totalDrops,
            avgCPU: allCPU.isEmpty ? 0 : allCPU.reduce(0, +) / Double(allCPU.count),
            peakCPU: allCPU.max() ?? 0,
            peakMemoryMB: peakMemoryMB,
            frameTimeBuckets: buildHistogram(allFrameTimes)
        )

        let formatter = ISO8601DateFormatter()
        return BenchmarkReport(
            timestamp: formatter.string(from: Date()),
            totalDurationSeconds: totalDuration,
            thermalState: thermalState,
            phases: phaseResults,
            overall: overall
        )
    }

    func writeReport(_ report: BenchmarkReport) {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let jsonURL = docs.appendingPathComponent("benchmark_report.json")
        try? report.asJSON().write(to: jsonURL, atomically: true, encoding: .utf8)

        let summaryURL = docs.appendingPathComponent("benchmark_summary.txt")
        try? formatSummary(report).write(to: summaryURL, atomically: true, encoding: .utf8)

        print("[BENCHMARK] Report written to \(docs.path)")
    }

    private func buildPhaseResult(from phase: PhaseData) -> BenchmarkPhaseResult {
        let duration = (phase.endTime ?? CACurrentMediaTime()) - phase.startTime
        let sortedFPS = phase.fpsSamples.sorted()
        let sortedFrameTimes = phase.frameTimes.sorted()

        return BenchmarkPhaseResult(
            name: phase.name,
            durationSeconds: duration,
            avgFPS: phase.fpsSamples.isEmpty ? 0 : phase.fpsSamples.reduce(0, +) / Double(phase.fpsSamples.count),
            minFPS: phase.fpsSamples.min() ?? 0,
            p5FPS: percentile(sortedFPS, 0.05),
            p50FrameTimeMs: percentile(sortedFrameTimes, 0.50),
            p95FrameTimeMs: percentile(sortedFrameTimes, 0.95),
            p99FrameTimeMs: percentile(sortedFrameTimes, 0.99),
            droppedFrames: phase.phaseDroppedFrames,
            avgCPU: phase.cpuSamples.isEmpty ? 0 : phase.cpuSamples.reduce(0, +) / Double(phase.cpuSamples.count),
            peakCPU: phase.cpuSamples.max() ?? 0,
            peakMemoryMB: phase.memorySamples.max() ?? 0,
            frameTimeBuckets: buildHistogram(phase.frameTimes)
        )
    }

    private func percentile(_ sorted: [Double], _ p: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        let idx = min(Int(Double(sorted.count) * p), sorted.count - 1)
        return sorted[max(0, idx)]
    }

    private func buildHistogram(_ frameTimes: [Double]) -> [String: Int] {
        var buckets: [String: Int] = [
            "<8ms": 0,
            "8-16.67ms": 0,
            "16.67-20ms": 0,
            "20-33ms": 0,
            "33-50ms": 0,
            ">50ms": 0,
        ]
        for t in frameTimes {
            switch t {
            case ..<8: buckets["<8ms", default: 0] += 1
            case ..<16.67: buckets["8-16.67ms", default: 0] += 1
            case ..<20: buckets["16.67-20ms", default: 0] += 1
            case ..<33: buckets["20-33ms", default: 0] += 1
            case ..<50: buckets["33-50ms", default: 0] += 1
            default: buckets[">50ms", default: 0] += 1
            }
        }
        return buckets
    }

    private func formatSummary(_ report: BenchmarkReport) -> String {
        var s = ""
        let bar = String(repeating: "\u{2550}", count: 50)
        s += "\(bar)\n"
        s += "  SPLITFLAPTV BENCHMARK REPORT\n"
        s += "  \(report.timestamp)\n"
        s += "  Thermal: \(report.thermalState) | Duration: \(f1(report.totalDurationSeconds))s\n"
        s += "\(bar)\n\n"

        for phase in report.phases {
            s += "\u{250C}\u{2500} \(phase.name) (\(f1(phase.durationSeconds))s)\n"
            s += "\u{2502}  FPS    avg: \(f1(phase.avgFPS))  min: \(f1(phase.minFPS))  P5: \(f1(phase.p5FPS))\n"
            s += "\u{2502}  Frame  P50: \(f1(phase.p50FrameTimeMs))ms  P95: \(f1(phase.p95FrameTimeMs))ms  P99: \(f1(phase.p99FrameTimeMs))ms\n"
            s += "\u{2502}  CPU    avg: \(f1(phase.avgCPU))%  peak: \(f1(phase.peakCPU))%\n"
            s += "\u{2502}  Memory peak: \(f1(phase.peakMemoryMB))MB\n"
            s += "\u{2502}  Dropped frames: \(phase.droppedFrames)\n"
            s += "\u{2514}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\u{2500}\n\n"
        }

        let o = report.overall
        s += "\(bar)\n"
        s += "  OVERALL\n"
        s += "  Avg FPS: \(f1(o.avgFPS)) | Min FPS: \(f1(o.minFPS)) | P5 FPS: \(f1(o.p5FPS))\n"
        s += "  P95 Frame: \(f1(o.p95FrameTimeMs))ms | P99 Frame: \(f1(o.p99FrameTimeMs))ms\n"
        s += "  Drops: \(o.droppedFrames) | Peak CPU: \(f1(o.peakCPU))% | Peak Mem: \(f1(o.peakMemoryMB))MB\n"
        s += "\(bar)\n"

        return s
    }

    private func f1(_ v: Double) -> String { String(format: "%.1f", v) }

    // MARK: - System metrics

    private static func processCPUUsage() -> Double {
        var threadsList: thread_act_array_t?
        var threadCount = mach_msg_type_number_t()

        guard task_threads(mach_task_self_, &threadsList, &threadCount) == KERN_SUCCESS,
              let threads = threadsList else { return 0 }

        var totalUsage: Double = 0
        for i in 0..<Int(threadCount) {
            var info = thread_basic_info_data_t()
            var infoCount = mach_msg_type_number_t(MemoryLayout<thread_basic_info_data_t>.size / MemoryLayout<integer_t>.size)
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(infoCount)) {
                    thread_info(threads[i], thread_flavor_t(THREAD_BASIC_INFO), $0, &infoCount)
                }
            }
            if result == KERN_SUCCESS && info.flags & TH_FLAGS_IDLE == 0 {
                totalUsage += Double(info.cpu_usage) / Double(TH_USAGE_SCALE) * 100
            }
        }

        vm_deallocate(mach_task_self_,
                      vm_address_t(bitPattern: threads),
                      vm_size_t(threadCount) * vm_size_t(MemoryLayout<thread_t>.size))
        return totalUsage
    }

    private static func processMemoryMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / (1024 * 1024)
    }
}

// MARK: - Display link proxy (plain NSObject to avoid actor issues)

private class DisplayLinkProxy: NSObject {
    unowned let monitor: PerformanceMonitor

    init(monitor: PerformanceMonitor) {
        self.monitor = monitor
    }

    @objc func tick(_ link: CADisplayLink) {
        monitor.handleTick(link)
    }
}

// MARK: - Overlay View

struct PerformanceOverlay: View {
    let monitor: PerformanceMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                fpsGauge
                Text("Drops: \(monitor.totalDroppedFrames)")
                Text(String(format: "CPU: %.0f%%", monitor.cpuUsage))
                Text(String(format: "Mem: %.0fMB", monitor.memoryMB))
            }
            .font(.system(size: 18, weight: .medium, design: .monospaced))

            if !monitor.currentPhaseName.isEmpty {
                Text("Phase: \(monitor.currentPhaseName)")
                    .font(.system(size: 14, weight: .regular, design: .monospaced))
                    .foregroundStyle(.cyan.opacity(0.9))
            }

            if monitor.sampleCount >= 60 {
                Text(monitor.baselineScore)
                    .font(.system(size: 14, weight: .regular, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.black.opacity(0.75))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var fpsGauge: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(fpsColor)
                .frame(width: 10, height: 10)
            Text(String(format: "%.0f FPS", monitor.fps))
        }
    }

    private var fpsColor: Color {
        if monitor.fps >= 55 { return .green }
        if monitor.fps >= 40 { return .yellow }
        return .red
    }
}
