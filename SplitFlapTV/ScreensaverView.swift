import SwiftUI

struct ScreensaverView: View {
    @State private var viewModel = BoardViewModel()
    @State private var coordinator = DrumCoordinator(rows: BoardViewModel.rows, columns: BoardViewModel.columns)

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
        }
        .focusable()
        .onMoveCommand { direction in
            switch direction {
            case .right: viewModel.skipToNext()
            case .left:  viewModel.skipToPrevious()
            default: break
            }
        }
        .onPress {
            viewModel.skipToNext()
        }
        .task {
            // Pre-initialize SoundManager during startup delay
            // (avoids 380ms main-thread block on first user interaction)
            _ = SoundManager.shared

            viewModel.onGridChange = { [coordinator] grid in
                coordinator.transition(to: grid)
            }
            await viewModel.start()
        }
    }
}

private extension View {
    func onPress(perform action: @escaping () -> Void) -> some View {
        self.onTapGesture(perform: action)
    }
}
