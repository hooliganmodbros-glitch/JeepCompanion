import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Shows the title bar and the bottom page bar while a finger is on the screen,
/// then fades them out a few seconds after the last touch so the screen is all content.
@MainActor
final class ChromeState: ObservableObject {
    @Published private(set) var visible = true
    private var hideTask: Task<Void, Never>?
    private let hideAfter: Duration = .seconds(1.5)

    func touchDown() {
        hideTask?.cancel()
        if !visible { withAnimation(.easeOut(duration: 0.2)) { visible = true } }
    }

    func touchUp() {
        hideTask?.cancel()
        hideTask = Task { [weak self, hideAfter] in
            try? await Task.sleep(for: hideAfter)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.35)) { self?.visible = false }
        }
    }
}

extension EnvironmentValues {
    /// Motion model passed without observing it, so views like Settings don't redraw 20 times a second.
    @Entry var motionRef: MotionModel? = nil
}

/// Watches every touch in the window without taking it from the views underneath.
private final class TouchSpy: UIGestureRecognizer, UIGestureRecognizerDelegate {
    var onDown: (() -> Void)?
    var onUp: (() -> Void)?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onDown?()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish(event) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish(event) }

    private func finish(_ event: UIEvent) {
        let stillDown = event.allTouches?.contains { $0.phase != .ended && $0.phase != .cancelled } ?? false
        if !stillDown {
            onUp?()
            state = .failed   // never claims the touch; resets for the next one
        }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

private final class TouchSpyHost: UIView {
    var onDown: (() -> Void)?
    var onUp: (() -> Void)?
    private weak var installed: TouchSpy?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let window, installed == nil else { return }
        let spy = TouchSpy(target: nil, action: nil)
        spy.onDown = { [weak self] in self?.onDown?() }
        spy.onUp = { [weak self] in self?.onUp?() }
        window.addGestureRecognizer(spy)
        installed = spy
    }
}

/// Put in the background of the root view; installs the touch watcher on its window.
struct TouchWatcher: UIViewRepresentable {
    let chrome: ChromeState

    func makeUIView(context: Context) -> UIView {
        let v = TouchSpyHost()
        v.isUserInteractionEnabled = false
        v.onDown = { [weak chrome] in chrome?.touchDown() }
        v.onUp = { [weak chrome] in chrome?.touchUp() }
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
