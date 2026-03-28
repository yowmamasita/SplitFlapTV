import SwiftUI

/// Orchestrates automated benchmark phases that stress-test the rendering pipeline.
/// Drives the BoardViewModel through warmup, rapid transitions, worst-case burst,
/// and sustained rendering while the PerformanceMonitor collects per-phase metrics.
@Observable @MainActor
final class BenchmarkRunner {
    var currentPhase: String = "Waiting"
    var phaseIndex: Int = 0
    let totalPhases: Int = 4
    var report: BenchmarkReport?
    var isRunning = false

    private let viewModel: BoardViewModel
    private let monitor: PerformanceMonitor

    init(viewModel: BoardViewModel, monitor: PerformanceMonitor) {
        self.viewModel = viewModel
        self.monitor = monitor
    }

    func run() async {
        isRunning = true
        monitor.resetBenchmark()

        do {
            // ── Phase 1: Warmup ──────────────────────────────────
            // Let the system settle: render one quote, allow JIT/caches to warm.
            phaseIndex = 1
            currentPhase = "Warmup"
            monitor.beginPhase("Warmup")
            viewModel.skipToNext()
            try await Task.sleep(for: .seconds(5))
            monitor.endPhase()

            // ── Phase 2: Rapid Transitions ───────────────────────
            // New quote every 3 seconds - 10 transitions total.
            // Stresses animation startup, cascade scheduling, and sound pooling.
            phaseIndex = 2
            currentPhase = "Rapid Transitions"
            monitor.beginPhase("Rapid Transitions")
            for _ in 0..<10 {
                viewModel.skipToNext()
                try await Task.sleep(for: .seconds(3))
            }
            monitor.endPhase()

            // ── Phase 3: Worst-Case Burst ────────────────────────
            // Alternate between all-space and all-tilde grids.
            // Space→tilde = 93 forward drum steps per tile (maximum distance).
            // Tests 132 tiles animating simultaneously at max rotation.
            phaseIndex = 3
            currentPhase = "Worst-Case Burst"
            monitor.beginPhase("Worst-Case Burst")
            for i in 0..<5 {
                let fill: Character = i.isMultiple(of: 2) ? "~" : " "
                viewModel.setBenchmarkGrid(fill)
                try await Task.sleep(for: .seconds(3))
            }
            monitor.endPhase()

            // ── Phase 4: Sustained ───────────────────────────────
            // Normal cadence: two quote changes over 30 seconds.
            // Measures steady-state rendering with typical workload.
            phaseIndex = 4
            currentPhase = "Sustained"
            monitor.beginPhase("Sustained")
            viewModel.skipToNext()
            try await Task.sleep(for: .seconds(20))
            viewModel.skipToNext()
            try await Task.sleep(for: .seconds(10))
            monitor.endPhase()

        } catch {
            monitor.endPhase()
        }

        // Generate and persist report
        let result = monitor.generateReport()
        monitor.writeReport(result)
        report = result
        currentPhase = "Complete"
        isRunning = false

        printSummary(result)
    }

    private func printSummary(_ report: BenchmarkReport) {
        print("")
        print("=== BENCHMARK COMPLETE ===")
        print("Avg FPS: \(String(format: "%.1f", report.overall.avgFPS))")
        print("Min FPS: \(String(format: "%.1f", report.overall.minFPS))")
        print("P5  FPS: \(String(format: "%.1f", report.overall.p5FPS))")
        print("P95 Frame: \(String(format: "%.1f", report.overall.p95FrameTimeMs))ms")
        print("P99 Frame: \(String(format: "%.1f", report.overall.p99FrameTimeMs))ms")
        print("Dropped: \(report.overall.droppedFrames)")
        print("Peak CPU: \(String(format: "%.1f", report.overall.peakCPU))%")
        print("Peak Mem: \(String(format: "%.1f", report.overall.peakMemoryMB))MB")
        print("Thermal: \(report.thermalState)")
        print("==========================")
    }
}
