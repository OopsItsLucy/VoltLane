import SwiftUI

/// The orthographic camera in cabinLayout.js uses a body-relative span.
/// Keep controls native so the renderer can never dispatch a car command.
struct CabinProjection {
    let size: CGSize
    let enlarged, truck, rightHand: Bool

    var unit: CGFloat {
        enlarged ? min(size.height * 1.82, size.width * 1.62) : min(size.height, size.width * 1.24)
    }
    var depth: CGFloat { truck ? 0.82 : 1 }
    var offset: CGFloat { enlarged ? -0.012 * depth : truck ? -0.062 : 0 }
    func project(_ x: CGFloat, _ z: CGFloat) -> CGPoint {
        CGPoint(x: size.width / 2 + unit * x, y: size.height / 2 + unit * (offset + depth * z))
    }

    /// The order is FL, FR, RL, RC, RR, steering wheel, windscreen.
    func anchor(_ n: Int) -> CGPoint {
        switch n {
        case 0,1: return project(n == 0 ? -0.067 : 0.067, -0.005)
        case 2...4: return project(CGFloat(n-3)*0.061, 0.143)
        case 5: return project(rightHand ? 0.067 : -0.067, -0.109)
        default: return project(0, -0.212)
        }
    }

    func target(_ n: Int) -> CGPoint {
        if size.height < 162 {
            let column: CGFloat
            switch n {
            case 0,3: column = 1
            case 1,4: column = 2
            case 2: column = 0
            case 5: column = rightHand ? 3 : 0
            default: column = rightHand ? 0 : 3
            }
            return CGPoint(x:25 + column * (size.width-56)/3, y:(2...4).contains(n) ? size.height-26:26)
        }
        let middle = size.width / 2
        let bottom = max(23, size.height - 23)
        let sign: CGFloat = n == 6 ? (rightHand ? -1 : 1) : anchor(n).x < middle ? -1 : 1
        let here = anchor(n)
        if enlarged {
            let at = anchor(0).y
            let x = n == 3 || n == 6 ? middle : middle + sign * max(46, abs(here.x-middle))
            let y = n >= 5 ? min(at - 46, here.y) :
                    n >= 2 ? max(at + 46, here.y) : at
            return CGPoint(x:x, y:min(bottom,max(23,y)))
        }
        let rail = max(46,min(middle - (size.height < 268 ? 78:25), unit * 0.236 + 44))
        let row = min(size.height/2+12, max(73, anchor(0).y))
        let gap = max(49, unit * 0.193)
        if n == 3 {
            return CGPoint(x:middle, y:min(bottom, project(0,0.323).y))
        }
        let y = n > 4 ? row-gap : n >= 2 ? row+gap : row
        return CGPoint(x:middle+rail*sign,y:min(bottom,max(23,y)))
    }
}

struct CabinMap: View {
    @EnvironmentObject private var g: Garage
    @Environment(\.accessibilityReduceMotion) private var reduce
    var covered = false
    @Binding var zoomed: Bool
    private var car: Telemetry { g.visibleCar }
    private var rightHand: Bool { g.bodyEvidence?.rightHandDrive == true }
    private var canShow: Bool { !g.menuOpen && !g.welcome && !covered && !g.reportMode }
    private var running: Bool { car.available && !car.snapshotOnly && car.flag(.climate) == true }

    private var tint: Color {
        guard let knob = car.adjuster(.climate), let inside = car.degrees(.inside) else { return Color(hex:"69D6FF") }
        let target = knob.unit == "°F" ? (knob.value - 32) * 5 / 9 : knob.value
        return Color(hex:target > inside + 0.3 ? "FF9866":"69D6FF")
    }
    var body: some View {
        GeometryReader { proxy in
            let map = CabinProjection(size:proxy.size,enlarged:zoomed,truck:g.shownBody.series == .truck,rightHand:rightHand)
            let moving = !reduce && !g.look.reduce && g.foreground && g.sceneActive
            if canShow && proxy.size.height >= 104 && proxy.size.width >= 206 {
                if running && g.look.effects {
                    VentLines(map:map,color:tint,moving:moving)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                heat(.leftSeat,L("Vorne links"),0,map)
                heat(.rightSeat,L("Vorne rechts"),1,map)
                heat(.rearLeft,L("Hinten links"),2,map)
                heat(.rearCenter,L("Hinten Mitte"),3,map)
                heat(.rearRight,L("Hinten rechts"),4,map)
                heat(.steering,L("Lenkrad"),5,map)
                if car[.defrost]?.valid == true {
                    let on = car.flag(.defrost) == true
                    zone(6,map,"windshield.front.and.heat.waves",L("Enteisen"),"cabin.defrost",
                         level:on ? 1:0,enabled:!g.networkBusy) {
                        g.useControl(.defrost,desired:!on)
                    }
                }
                let title = zoomed ? L("Auto ansehen") : L("Innenraum")
                Button { zoomed.toggle() } label: {
                    Image(systemName: zoomed ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.sf(14,.medium)).foregroundStyle(.white.opacity(0.9))
                        .frame(width:32,height:32).background(.white.opacity(0.08),in:Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.13),lineWidth:0.75))
                        .frame(width:44,height:44).contentShape(Circle())
                }
                .buttonStyle(SpringPress()).help(title).accessibilityLabel(title)
                .accessibilityIdentifier("cabin.zoom")
                .position(x:proxy.size.width-31,y:proxy.size.height-30)
            }
        }
        .accessibilityElement(children:.contain).accessibilityIdentifier("cabin.map")
        .accessibilityHidden(!canShow).allowsHitTesting(canShow)
    }

    @ViewBuilder private func heat(_ key:Entity,_ label:String,_ n:Int,_ map:CabinProjection)->some View {
        if let item=car[key],item.valid,let levels=item.attributes["options"] as? [String],
           let next=CabinHeater.next(after:g.cabinInput.level(key, fallback:item.state),allowed:levels) {
            let action=Request.setLevel(key,next)
            zone(n,map,n == 5 ? "steeringwheel" : "heat.waves",label,"cabin.heat." + key.rawValue,
                 level:CabinHeater.bars(g.cabinInput.level(key, fallback:item.state)),enabled:g.canChooseHeat(action)) {
                g.setCabin(action)
            }
        }
    }

    @ViewBuilder private func zone(_ n:Int,_ map:CabinProjection,_ icon:String,_ label:String,_ id:String,
                                   level:Int,enabled:Bool,action:@escaping ()->Void)->some View {
        let source=map.anchor(n), point=map.target(n)
        let active=level>0
        let hot=Color(hex:"FFAC69")
        if !zoomed && map.size.height >= 162 {
            // Keep the entire silhouette in view on a phone. Each leader terminates
            // on its seat. Tapping the seat itself remains a shortcut.
            Canvas { c,_ in
                var path=Path()
                path.move(to:point)
                path.addLine(to:source)
                c.stroke(path, with:.color(.black.opacity(0.54)),lineWidth:2)
                c.stroke(path, with:.color(active ? hot.opacity(0.8) : .white.opacity(0.55)),lineWidth:0.9)
                let dot=Path(ellipseIn:CGRect(x:source.x-3,y:source.y-3,width:6,height:6))
                c.fill(dot,with:.color(active ? hot : .white))
                c.stroke(dot,with:.color(.black.opacity(0.46)),lineWidth:1.3)
            }
            .allowsHitTesting(false).accessibilityHidden(true)
            let area = min(43,map.unit * 0.058)
            Button(action:action) { Color.clear.frame(width:area,height:area).contentShape(Rectangle()) }
                .buttonStyle(.plain).disabled(!enabled).accessibilityHidden(true)
                .position(source)
        }
        let size:CGFloat = zoomed && map.unit < 600 ? 32 : 38
        Button(action:action) {
            VStack(spacing:3) {
                Image(systemName:icon).font(.sf(n >= 5 ? 17 : 14,.semibold))
                if n < 5 || (n == 5 && active) {
                    HStack(spacing:2) {
                        ForEach(0..<3,id:\.self){ i in
                            Capsule().fill(i<level ? hot : Color.white.opacity(0.35)).frame(width:5,height:2.5)
                        }
                    }
                }
            }
            .foregroundStyle(active ? Color(hex:"FFBA83") : .white)
            .frame(width:size,height:size)
            .background((active ? Color(hex:"87391A") : Color(hex:"141B23")).opacity(zoomed ? 0.83:0.94),in:Circle())
            .overlay(Circle().strokeBorder(active ? hot.opacity(0.66) : .white.opacity(0.22),lineWidth:0.85))
            .shadow(color:active ? .orange.opacity(0.43) : .black.opacity(0.24),radius:active ? 9:4)
            .frame(width:44,height:44).contentShape(Circle())
        }
        .buttonStyle(SpringPress()).disabled(!enabled).opacity(enabled ? 1:0.61)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityValue(level == 0 ? L("Aus") : n == 6 ? L("Ein") : L("Stufe {0}",String(level)))
        .accessibilityHint(n == 6 ? "" : L("Heizstufe wechseln"))
        .accessibilityIdentifier(id)
        .position(point)
    }
}

enum CabinHeater {
    static func bars(_ value:String)->Int {
        switch value { case "high":return 3;case "medium":return 2;case "low":return 1;default:return 0 }
    }
    static func next(after current:String,allowed:[String])->String? {
        let options=["off","high","medium","low"].filter(allowed.contains)
        guard options.count>1,options.contains("off"),let position=options.firstIndex(of:current) else{return nil}
        return options[(position+1)%options.count]
    }
}

private struct VentLines: View {
    var map: CabinProjection
    var color: Color
    var moving: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: 1/24.0,paused: !moving)) { context in
            let phase = moving ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:2.2)/2.2 : 0.37
            Canvas { c,s in
                let scale = map.unit/540
                c.translateBy(x:s.width/2,y:map.project(0,0).y)
                c.scaleBy(x:scale,y:scale*map.depth)
                c.blendMode = .plusLighter
                for a in [-1.0,1.0] {
                    for i in -2...2 {
                        let dx=Double(i)
                        let x=a*(32+dx*7.1)
                        var path=Path()
                        path.move(to:.init(x:x,y:-76))
                        path.addCurve(to:.init(x:a*(32+dx*9.5),y:58-abs(dx)*9),control1:.init(x:x-a*6,y:-39),control2:.init(x:x+a*6,y:-8))
                        c.stroke(path, with:.linearGradient(.init(colors:[color.opacity(0.09),color.opacity(0.24),color.opacity(0)]), startPoint:.init(x:x,y:-76),endPoint:.init(x:x,y:55)),lineWidth:4)
                        let pulse=(phase+0.062*abs(dx)).truncatingRemainder(dividingBy:1.0)
                        c.stroke(path.trimmedPath(from:pulse*0.73,to:min(1,pulse*0.73+0.255)),with:.color(color.opacity(0.59*sin(pulse*Double.pi))),style:.init(lineWidth:2,lineCap:.round))
                    }
                }
            }
        }
    }
}
