import Foundation

struct GarageDestination: Equatable {
    let page: Module
    var inspector: Int = 0

    static func finishSwipe(distance: CGFloat, velocity: CGFloat, width: CGFloat) -> Bool {
        guard width > 0, distance >= 20, velocity > -240 else { return false }
        let threshold = min(210, width * 0.39)
        return distance >= threshold || (velocity > 480 && distance + velocity * 0.19 > threshold)
    }
}

@MainActor extension Garage {
    var canGoBack: Bool {
        !welcome && overlay == nil && !approvalBusy && !planSaving && !inFlight && !waiting && !setupRunning
            && (menuOpen || immersive || page != .overview)
    }

    var backTarget: GarageDestination {
        if menuOpen || immersive { return GarageDestination(page: page, inspector: studioTab) }
        return backPath.last ?? GarageDestination(page: .overview)
    }

    func go(_ module: Module, inspector: Int = 0) {
        if module == .overview {
            backPath.removeAll()
        } else if module != page {
            let item = GarageDestination(page: page, inspector: page == .personalize ? studioTab : 0)
            if backPath.last != item { backPath.append(item) }
            if backPath.count > 16 { backPath.removeFirst() }
        }
        showPage(module, inspector: inspector)
    }

    func goBack() {
        guard canGoBack else { return }
        if menuOpen { menuOpen = false; return }
        if immersive {
            immersive = false
            camera(currentCamera(for: page), returning: true)
            return
        }
        let previous = backPath.popLast() ?? GarageDestination(page: .overview)
        if previous.page == .overview { backPath.removeAll() }
        showPage(previous.page, inspector: previous.inspector)
    }
}
