import SwiftUI

/// Full-screen benchmark mode that renders the live board while running
/// automated stress tests and displaying results.
struct BenchmarkView: View {
    @State private var viewModel = BoardViewModel()
    @State private var coordinator = DrumCoordinator(rows: BoardViewModel.rows, columns: BoardViewModel.columns)
    @State private var monitor = PerformanceMonitor()
    @State private var runner: BenchmarkRunner?

    var body: some View {
        ZStack {
            Color.black

            BoardView(
                coordinator: coordinator,
                rows: BoardViewModel.rows,
                columns: BoardViewModel.columns
            )
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.black)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(Color(white: 0.04), lineWidth: 0.5)
                    )
            )
            .padding(.horizontal, 80)
            .padding(.vertical, 60)

            // Overlays
            VStack {
                benchmarkHeader
                Spacer()
                PerformanceOverlay(monitor: monitor)
            }
            .padding(24)

            // Results modal when complete
            if let report = runner?.report {
                resultsOverlay(report)
            }
        }
        .ignoresSafeArea()
        .task {
            _ = SoundManager.shared

            viewModel.onGridChange = { [coordinator] grid in
                coordinator.transition(to: grid)
            }
            monitor.start()
            let r = BenchmarkRunner(viewModel: viewModel, monitor: monitor)
            runner = r
            await r.run()
        }
    }

    // MARK: - Benchmark Header

    private var benchmarkHeader: some View {
        HStack(spacing: 16) {
            if let runner, runner.isRunning {
                ProgressView()
                    .tint(.white)
                Text("Benchmarking: \(runner.currentPhase)")
                    .font(.system(size: 20, weight: .semibold, design: .monospaced))
                Text("[\(runner.phaseIndex)/\(runner.totalPhases)]")
                    .font(.system(size: 18, weight: .regular, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.6))
            } else if runner?.report != nil {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.system(size: 22))
                Text("Benchmark Complete")
                    .font(.system(size: 20, weight: .semibold, design: .monospaced))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.black.opacity(0.8))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Results Overlay

    private func resultsOverlay(_ report: BenchmarkReport) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("BENCHMARK RESULTS")
                    .font(.system(size: 24, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)

                Text("Thermal: \(report.thermalState) | Duration: \(String(format: "%.0fs", report.totalDurationSeconds))")
                    .font(.system(size: 16, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.7))

                Divider().background(.white.opacity(0.3))

                ForEach(report.phases, id: \.name) { phase in
                    phaseRow(phase)
                }

                Divider().background(.white.opacity(0.3))

                overallRow(report.overall)

                Divider().background(.white.opacity(0.3))

                histogramRow(report.overall.frameTimeBuckets)
            }
            .padding(24)
        }
        .frame(maxWidth: 720, maxHeight: 520)
        .background(.black.opacity(0.92))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.white.opacity(0.2), lineWidth: 1)
        )
    }

    private func phaseRow(_ phase: BenchmarkPhaseResult) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(phase.name)
                .font(.system(size: 18, weight: .semibold, design: .monospaced))
                .foregroundStyle(.cyan)

            HStack(spacing: 24) {
                metricLabel("FPS", String(format: "%.1f avg / %.1f min", phase.avgFPS, phase.minFPS))
                metricLabel("CPU", String(format: "%.0f%% avg / %.0f%% peak", phase.avgCPU, phase.peakCPU))
                metricLabel("Drops", "\(phase.droppedFrames)")
            }

            HStack(spacing: 24) {
                metricLabel("P95 Frame", String(format: "%.1fms", phase.p95FrameTimeMs))
                metricLabel("P99 Frame", String(format: "%.1fms", phase.p99FrameTimeMs))
                metricLabel("Memory", String(format: "%.0fMB", phase.peakMemoryMB))
            }
        }
        .padding(.vertical, 4)
    }

    private func overallRow(_ overall: BenchmarkPhaseResult) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("OVERALL")
                .font(.system(size: 20, weight: .bold, design: .monospaced))
                .foregroundStyle(.green)

            HStack(spacing: 24) {
                metricLabel("Avg FPS", String(format: "%.1f", overall.avgFPS), large: true)
                metricLabel("Min FPS", String(format: "%.1f", overall.minFPS), large: true)
                metricLabel("P5 FPS", String(format: "%.1f", overall.p5FPS), large: true)
            }

            HStack(spacing: 24) {
                metricLabel("P95 Frame", String(format: "%.1fms", overall.p95FrameTimeMs))
                metricLabel("P99 Frame", String(format: "%.1fms", overall.p99FrameTimeMs))
                metricLabel("Total Drops", "\(overall.droppedFrames)")
            }

            HStack(spacing: 24) {
                metricLabel("Peak CPU", String(format: "%.0f%%", overall.peakCPU))
                metricLabel("Peak Memory", String(format: "%.0fMB", overall.peakMemoryMB))
            }
        }
        .padding(.vertical, 4)
    }

    private func histogramRow(_ buckets: [String: Int]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("FRAME TIME DISTRIBUTION")
                .font(.system(size: 16, weight: .semibold, design: .monospaced))
                .foregroundStyle(.yellow)

            let orderedKeys = ["<8ms", "8-16.67ms", "16.67-20ms", "20-33ms", "33-50ms", ">50ms"]
            let total = max(1, buckets.values.reduce(0, +))

            ForEach(orderedKeys, id: \.self) { key in
                let count = buckets[key] ?? 0
                let pct = Double(count) / Double(total) * 100
                HStack(spacing: 8) {
                    Text(key)
                        .frame(width: 120, alignment: .trailing)
                    GeometryReader { geo in
                        Rectangle()
                            .fill(barColor(for: key))
                            .frame(width: geo.size.width * CGFloat(pct / 100))
                    }
                    .frame(height: 14)
                    Text(String(format: "%.1f%%", pct))
                        .frame(width: 70, alignment: .leading)
                }
                .font(.system(size: 13, weight: .regular, design: .monospaced))
                .foregroundStyle(.white.opacity(0.8))
            }
        }
        .padding(.vertical, 4)
    }

    private func barColor(for bucket: String) -> Color {
        switch bucket {
        case "<8ms", "8-16.67ms": return .green
        case "16.67-20ms": return .yellow
        case "20-33ms": return .orange
        default: return .red
        }
    }

    private func metricLabel(_ title: String, _ value: String, large: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 12, weight: .regular, design: .monospaced))
                .foregroundStyle(.white.opacity(0.5))
            Text(value)
                .font(.system(size: large ? 22 : 16, weight: .medium, design: .monospaced))
                .foregroundStyle(.white)
        }
    }
}
