#if os(iOS)
import SwiftUI
import UIKit

/// Use the system edge recognition distance, acceleration and cancellation.
/// The recognizer works at the physical display edge even in landscape. A
/// gesture beginning on the car, slider or mileage chart belongs to that view.
private struct BackEdgeReader: UIViewRepresentable {
    let enabled: Bool
    let changed: (CGFloat) -> Void
    let ended: (CGFloat, CGFloat, Bool) -> Void

    final class Host: UIView, UIGestureRecognizerDelegate {
        var changed: ((CGFloat) -> Void)?
        var ended: ((CGFloat, CGFloat, Bool) -> Void)?
        private(set) lazy var edge: UIScreenEdgePanGestureRecognizer = {
            let edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(receive(_:)))
            edge.edges = .left
            edge.delegate = self
            edge.maximumNumberOfTouches = 1
            edge.cancelsTouchesInView = true
            return edge
        }()
        // Some landscape orientations reserve the sensor-side edge
        // for the system. Keep the same activation zone measured in the
        // window's coordinates, including its non-content safe area.
        private(set) lazy var wide: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(receive(_:)))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            pan.cancelsTouchesInView = true
            return pan
        }()
        override func didMoveToWindow() {
            super.didMoveToWindow()
            for item in [edge, wide] where item.view !== window {
                item.view?.removeGestureRecognizer(item)
                window?.addGestureRecognizer(item)
            }
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let window else { return false }
            let landscape = window.bounds.width > window.bounds.height
            let x = touch.location(in: window).x
            if gestureRecognizer === wide { return landscape && x >= 0 && x <= 24 }
            return !landscape
        }
        override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let recognizer = gestureRecognizer as? UIPanGestureRecognizer, let window, window.isKeyWindow,
                  window.rootViewController?.presentedViewController == nil else { return false }
            let v = recognizer.velocity(in: window)
            return v.x > 0 && v.x > abs(v.y)
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            (gestureRecognizer === edge || gestureRecognizer === wide) && otherGestureRecognizer is UIPanGestureRecognizer
                && !(otherGestureRecognizer is UIScreenEdgePanGestureRecognizer)
        }
        @objc private func receive(_ sender: UIPanGestureRecognizer) {
            let x = max(0, sender.translation(in: window).x)
            switch sender.state {
            case .began, .changed: changed?(x)
            case .ended: ended?(x, sender.velocity(in: window).x, true)
            case .cancelled, .failed: ended?(0, 0, false)
            default: break
            }
        }
    }

    func makeUIView(context: Context) -> Host {
        let view = Host()
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        return view
    }
    func updateUIView(_ host: Host, context: Context) {
        host.changed = changed
        host.ended = ended
        host.edge.isEnabled = enabled
        host.wide.isEnabled = enabled
    }
    static func dismantleUIView(_ host: Host, coordinator: ()) {
        host.ended = nil
        host.changed = nil
        host.edge.view?.removeGestureRecognizer(host.edge)
        host.wide.view?.removeGestureRecognizer(host.wide)
    }
}

struct AppleEdgeReturn: ViewModifier {
    @EnvironmentObject private var g: Garage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scene
    @State private var offset: CGFloat = 0
    @State private var pending: GarageDestination?
    @State private var finishing = false
    let size: CGSize
    private var allowed: Bool { scene == .active && g.canGoBack }
    private var reduced: Bool { reduceMotion || g.look.reduce }
    private var width: CGFloat { max(1, size.width) }
    func body(content: Content) -> some View {
        content
            .offset(x: reduced ? 0 : offset)
            .background(alignment: .leading) {
                if offset > 0 && !reduced {
                    let page = pending?.page ?? g.backTarget.page
                    ZStack {
                        Color.ink
                        LinearGradient(colors: [g.color.opacity(0.10), .clear], startPoint: .leading, endPoint: .trailing)
                        VStack(spacing: 12) {
                            Image(systemName: page.icon).font(.system(size: 28, weight: .medium)).foregroundStyle(g.color)
                            Text(page.title).font(.sf(14, .semibold)).lineLimit(2).multilineTextAlignment(.center)
                        }
                        .frame(width: 132)
                        .opacity(min(1, max(0, offset - 30) / 90))
                        .offset(x: (offset - width) * 0.5)
                    }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .background {
                BackEdgeReader(enabled: allowed && !finishing, changed: move, ended: end)
                    .frame(width: 0, height: 0)
            }
            .onChange(of: g.page) { _,_ in reset() }
            .onChange(of: size.width) { _,_ in reset() }
            .onChange(of: allowed) { _, active in if !active { reset() } }
            .accessibilityAction(.escape) { if allowed { g.goBack() } }
    }
    private func move(_ x: CGFloat) {
        guard allowed, !finishing else { return }
        if pending == nil { pending = g.backTarget }
        offset = min(width, x)
    }
    private func end(_ x: CGFloat, _ speed: CGFloat, _ finished: Bool) {
        guard !finishing, pending != nil else { return }
        guard allowed, finished, pending == g.backTarget,
              GarageDestination.finishSwipe(distance: x, velocity: speed, width: width) else {
            withAnimation(reduced ? nil : .snappy(duration: 0.2)) { reset() }
            return
        }
        if reduced { g.goBack(); reset(); return }
        finishing = true
        withAnimation(.easeOut(duration: 0.16), completionCriteria: .logicallyComplete) {
            offset = width
        } completion: {
            if finishing && allowed && pending == g.backTarget { g.goBack() }
            reset()
        }
    }
    private func reset() { pending = nil; offset = 0; finishing = false }
}
#endif
