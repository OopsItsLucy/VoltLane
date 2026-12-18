import SwiftUI

/// The car owns gestures starting on its surface. The drawer and margins
/// scroll in front of it while the car compensates for part of the movement.
struct StageScroll: View {
    @EnvironmentObject private var g: Garage
    let inset: CGFloat
    let center: CGFloat
    let height: CGFloat
    @Namespace private var space
    private var access: Bool { g.page == .control }
    var body: some View {
        VStack(spacing: 0) {
            let stageSpace = space
            let header = CompactHeader(inset: inset, hasStage: true, previewHeight: height, titleOnly: true)
                .centeredWidth(center)
            if g.menuOpen {
                header.accessibilityRepresentation { EmptyView() }.allowsHitTesting(false)
            } else {
                header
            }
            GeometryReader { bounds in
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(spacing: 0) {
                            StageLayer(space: space, height: height, inset: inset, access: access)
                                .frame(height: height).id("carStage")
                            drawer
                                .frame(minHeight: max(0, bounds.size.height), alignment: .top)
                                .background(alignment: .top) {
                                    UnevenRoundedRectangle(
                                        topLeadingRadius: 34, topTrailingRadius: 34, style: .continuous
                                    ).fill(Color.ink)
                                        .overlay(alignment: .top) {
                                            PanelLight().clipShape(UnevenRoundedRectangle(
                                                topLeadingRadius: 34, topTrailingRadius: 34, style: .continuous))
                                        }
                                        .overlay(alignment: .top) {
                                            UnevenRoundedRectangle(
                                                topLeadingRadius: 34, topTrailingRadius: 34, style: .continuous
                                            ).strokeBorder(
                                                LinearGradient(
                                                    colors: [.white.opacity(0.08), .clear],
                                                    startPoint: .top, endPoint: .bottom), lineWidth: 0.8
                                            ).frame(height: 76)
                                        }
                                        .shadow(color: .black.opacity(0.29), radius: 16, y: -3)
                                }
                                .zIndex(1)
                        }.centeredWidth(center)
                        // Correct the entire stack together, including the camera bar.
                        // A rubber band must never translate the WebGL viewport offstage.
                        .visualEffect { view, proxy in
                            let pull = max(0,proxy.frame(in:.named(stageSpace)).minY)
                            return view.offset(y: -pull)
                        }
                    }
                    .contentMargins(.bottom, 68, for: .scrollContent)
                    .overlay(alignment: .bottom) {
                        LinearGradient(stops: [
                            .init(color: Color.ink.opacity(0), location: 0),
                            .init(color: Color.ink.opacity(0.87), location: 0.27),
                            .init(color: Color.ink, location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                        .frame(height: 84).ignoresSafeArea(.container,edges:.bottom)
                        .allowsHitTesting(false).accessibilityHidden(true)
                    }
                    .coordinateSpace(name: space)
                    .accessibilityIdentifier("cockpit.scroll")
                    .accessibilityHidden(g.menuOpen)
                    .scrollIndicators(.hidden)
                    .scrollDismissesKeyboard(.interactively)
                    .scrollBounceBehavior(.basedOnSize)
                    .onChange(of: g.page) { _, _ in reader.scrollTo("carStage", anchor: .top) }
                    .onChange(of: g.serial) { _, _ in
                        if g.page == .energy && g.replay { reader.scrollTo("carStage", anchor: .top) }
                    }
                }
            }
        }
        .background(alignment: .top) {
            ZStack(alignment: .top) {
                Color.ink
                Backdrop(light:g.showWinter ? .midnight : g.look.light, bias:g.page == .overview ? 0.53 : 0.47)
                    .frame(height:height + (g.page == .overview ? 210 : 146))
                    .mask(LinearGradient(stops:[
                        .init(color:.black,location:0),.init(color:.black,location:0.68),
                        .init(color:.clear,location:1)
                    ],startPoint:.top,endPoint:.bottom))
            }.ignoresSafeArea()
        }
    }

    private var drawer: some View {
        VStack(spacing: 0) {
            Capsule().fill(.white.opacity(0.17)).frame(width: 29, height: 3)
                .padding(.top, 9).padding(.bottom, 12)
                .accessibilityHidden(true)
            if g.page == .overview {
                ShortcutBar(compact:true).padding(.horizontal,-6).padding(.bottom,22)
            }
            Details(compact: true)
        }
        .padding(.horizontal, inset).padding(.bottom, 32)
        .frame(maxWidth: .infinity, alignment: .top)
    }
}

private struct StageLayer: View {
    let space: Namespace.ID
    let height: CGFloat
    let inset: CGFloat
    let access: Bool
    @EnvironmentObject private var g: Garage
    @Environment(\.accessibilityReduceMotion) private var reduce

    private enum Visibility { case shown, moving, covered }
    @State private var visibility = Visibility.shown

    var body: some View {
        let reduced = reduce || g.look.reduce
        let section = space
        let h = max(1, height)
        let covered = visibility == .covered
        let climate = g.page == .climate && !g.welcome && !g.reportMode
        let cameraSpace: CGFloat = access || climate ? 0 : 30
        ZStack(alignment: .bottom) {
            Group {
                if climate { CabinMap(covered: covered) }
                else { StudioSurface(covered: covered, inDrawer: true) }
            }
                .frame(maxWidth: .infinity)
                .frame(height:max(80,height-cameraSpace))
                .clipped().padding(.bottom, cameraSpace)
                .visualEffect { view, proxy in
                    let distance = min(h, max(0, -proxy.frame(in: .named(section)).minY))
                    let progress = distance / h
                    return view.opacity(max(0, 1 - progress * progress * 1.24))
                        .offset(y: reduced ? 0 : distance * 0.86)
                }
                .allowsHitTesting(!covered).accessibilityHidden(covered)
            if !access && !climate {
                CameraStrip(compact: true)
                    .padding(.horizontal, inset).padding(.bottom, 8)
                    .frame(height: height, alignment: .bottom)
                    .visualEffect { view, proxy in
                        let progress = max(0, -proxy.frame(in: .named(section)).minY / h)
                        return view.opacity(max(0, 1 - 4.5 * progress))
                    }
                    .allowsHitTesting(visibility == .shown).accessibilityHidden(visibility != .shown)
            }
        }
        // Only crossings change SwiftUI state. Geometry never drives the WebKit bridge.
        .onGeometryChange(for: Visibility.self) { proxy in
            let progress = -proxy.frame(in: .named(section)).minY / h
            return progress >= 0.985 ? .covered : progress >= 0.16 ? .moving : .shown
        } action: { visibility = $0 }
    }
}
