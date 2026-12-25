import SwiftUI

/// A button that performs `hold` while pressed past a short delay and `release`
/// when lifted, without also firing the normal tap action.
struct HoldButton<Label: View>: View {
    let action: () -> Void
    var hold: (() -> Void)? = nil
    var release: (() -> Void)? = nil
    @ViewBuilder var label: () -> Label
    @State private var pressed = false
    @State private var activeHold = false
    @State private var suppressTap = false
    @State private var timer: Task<Void,Never>?

    var body: some View {
        Button {
            if suppressTap { suppressTap = false; return }
            action()
        } label: {
            label()
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard hold != nil, !pressed else { return }
                    pressed = true
                    timer = Task { @MainActor in
                        do { try await Task.sleep(for:.milliseconds(450)) } catch { return }
                        guard !Task.isCancelled, pressed else { return }
                        activeHold = true
                        suppressTap = true
                        hold?()
                    }
                }
                .onEnded { _ in
                    pressed = false
                    timer?.cancel(); timer = nil
                    if activeHold {
                        activeHold = false
                        release?()
                        DispatchQueue.main.asyncAfter(deadline:.now() + 0.25) {
                            if !pressed { suppressTap = false }
                        }
                    }
                }
        )
        .onDisappear {
            timer?.cancel(); timer = nil
            if activeHold { activeHold = false; release?() }
        }
    }
}
