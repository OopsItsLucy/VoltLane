import SwiftUI

/// The illustration is intentionally separate from the safety-critical
/// availability checks. Even in the showroom a seat needs a known level.
struct CabinMap: View {
    @EnvironmentObject private var g: Garage
    @Environment(\.accessibilityReduceMotion) private var reduce
    var covered = false
    private var car: Telemetry { g.visibleCar }
    private var rightHand: Bool { g.bodyEvidence?.rightHandDrive == true }
    private var running: Bool { car.available && !car.snapshotOnly && car.flag(.climate) == true }
    private var warm: Bool {
        guard let target = car.adjuster(.climate)?.value, let current = car.degrees(.inside) else { return false }
        return target > current + 0.3
    }
    private var tint: Color { warm ? Color(hex:"FF9866") : Color(hex:"69D6FF") }
    private var canShow: Bool { !g.menuOpen && !g.welcome && !covered && !g.reportMode }

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / 310, proxy.size.height / 317)
            let span = max(0.01,scale)
            let withMotion = canShow && !reduce && !g.look.reduce && g.foreground && g.sceneActive
            ZStack {
                RadialGradient(colors:[(running ? tint : g.color).opacity(running ? 0.18:0.065), .clear],
                               center:.center,startRadius:10,endRadius:182*span)
                    .allowsHitTesting(false)
                CabinBase(paint:g.look.paint, leather:g.look.seats, rightHand:rightHand,
                          square:g.shownBody.series == .truck)
                    .allowsHitTesting(false)
                if running {
                    VentLines(color:tint,moving:withMotion)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                if canShow {
                    let spacing = max(46, 60*span)
                    let push = max(43,60*span)
                    heat(.leftSeat,L("Vorne links")).offset(x:-push, y:6*span)
                    heat(.rightSeat,L("Vorne rechts")).offset(x:push, y:6*span)
                    heat(.rearLeft,L("Hinten links")).offset(x:-spacing, y:86*span)
                    heat(.rearCenter,L("Hinten Mitte")).offset(y:86*span)
                    heat(.rearRight,L("Hinten rechts")).offset(x:spacing, y:86*span)
                    heat(.steering,L("Lenkrad"),steering:true)
                        .offset(x:(rightHand ? 1 : -1)*push, y:-61*span)
                    if car[.defrost]?.valid == true {
                        let on = car.flag(.defrost) == true
                        Button {
                            g.useControl(.defrost,desired:!on)
                        } label: {
                            Image(systemName:"windshield.front.and.heat.waves")
                                .font(.sf(19,.semibold)).foregroundStyle(on ? Color.orange : Color.white)
                                .frame(width:47,height:33)
                                .background(.black.opacity(0.47),in:Capsule())
                                .frame(minWidth:48,minHeight:44)
                        }
                        .buttonStyle(SpringPress()).disabled(g.networkBusy)
                        .accessibilityLabel(L("Enteisen"))
                        .accessibilityValue(on ? L("Ein"):L("Aus"))
                        .accessibilityIdentifier("cabin.defrost")
                        .offset(y:-116*span)
                    }
                }
            }
            .frame(width:proxy.size.width,height:proxy.size.height)
        }
        .accessibilityElement(children:.contain).accessibilityIdentifier("cabin.map")
        .accessibilityHidden(!canShow).allowsHitTesting(canShow)
    }

    @ViewBuilder private func heat(_ key:Entity,_ label:String,steering:Bool=false)->some View {
        if let item=car[key],item.valid,let levels=item.attributes["options"] as? [String],
           let next=CabinHeater.next(after:item.state,allowed:levels) {
            let count=CabinHeater.bars(item.state)
            let action=Request.setLevel(key,next)
            let enabled=g.can(action)
            Button { g.request(action) } label: {
                VStack(spacing:3) {
                    Image(systemName:steering ? "steeringwheel" : "heat.waves")
                        .font(.sf(steering ? 19 : 15,.semibold))
                    if !steering || count>0 {
                        HStack(spacing:2.5) {
                            ForEach(0..<3,id:\.self){ i in
                                Capsule().fill(i<count ? Color(hex:"FFAC69") : Color.white.opacity(0.31))
                                    .frame(width:5.5,height:2.5)
                            }
                        }
                    }
                }
                .foregroundStyle(count>0 ? Color(hex:"FFBA83") : .white)
                .frame(width:38,height:38)
                .background(count>0 ? Color(hex:"8D381D").opacity(0.94) : .black.opacity(0.58),in:Circle())
                .overlay(Circle().strokeBorder(.white.opacity(count>0 ? 0.32 : 0.17),lineWidth:0.85))
                .shadow(color:count>0 ? .orange.opacity(0.66) : .black.opacity(0.21), radius:count>0 ? 14:4)
                .frame(width:44,height:44).contentShape(Circle())
            }
            .buttonStyle(SpringPress()).disabled(!enabled).opacity(enabled ? 1:0.61)
            .accessibilityLabel(label)
            .accessibilityValue(count == 0 ? L("Aus") : L("Stufe {0}",String(count)))
            .accessibilityHint(L("Heizstufe wechseln"))
            .accessibilityIdentifier("cabin.heat." + key.rawValue)
        }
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
    var color: Color
    var moving: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: 1/24.0,paused: !moving)) { context in
            let phase = moving ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:2.2)/2.2 : 0.37
            Canvas { c,s in
                let scale = min(s.width/310,s.height/317)
                c.translateBy(x:s.width/2,y:s.height/2)
                c.scaleBy(x:scale,y:scale)
                c.blendMode = .plusLighter
                for a in [-1.0,1.0] {
                    for i in -3...3 {
                        let dx=Double(i)
                        let x=a*(44+dx*8.6)
                        var path=Path()
                        path.move(to:.init(x:x,y:-76))
                        path.addCurve(to:.init(x:a*(46+dx*14),y:58-abs(dx)*9),control1:.init(x:x-a*6,y:-39),control2:.init(x:x+a*21,y:-8))
                        c.stroke(path, with:.linearGradient(.init(colors:[color.opacity(0.09),color.opacity(0.24),color.opacity(0)]), startPoint:.init(x:x,y:-76),endPoint:.init(x:x,y:55)),lineWidth:5)
                        let pulse=(phase+0.062*abs(dx)).truncatingRemainder(dividingBy:1.0)
                        c.stroke(path.trimmedPath(from:pulse*0.73,to:min(1,pulse*0.73+0.255)),with:.color(color.opacity(0.59*sin(pulse*Double.pi))),style:.init(lineWidth:2,lineCap:.round))
                    }
                }
            }
        }
    }
}

/// A continuous painted sill, recessed footwells, stitched cushions and
/// separate headrests keep the hit targets readable on every paint colour.
private struct CabinBase: View, Equatable {
    let paint, leather: String
    let rightHand,square: Bool
    var body: some View {
        Canvas { c, size in
            let scale = min(size.width/310,size.height/317)
            c.translateBy(x:size.width/2,y:size.height/2)
            c.scaleBy(x:scale,y:scale)
            let body = Color(hex:paint), seat = Color(hex:leather)
            func grad(_ p:Path,_ colors:[Color],_ from:CGPoint,_ to:CGPoint){
                c.fill(p,with:.linearGradient(.init(colors:colors),startPoint:from,endPoint:to))
            }
            func block(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat)->Path{
                Path(roundedRect:.init(x:x,y:y,width:w,height:h),cornerRadius:r,style:.continuous)
            }
            func oval(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat)->Path{
                Path(ellipseIn:.init(x:x-w/2,y:y-h/2,width:w,height:h))
            }
            func P(_ x:CGFloat,_ y:CGFloat)->CGPoint { CGPoint(x:x,y:y) }
            let dark=Color(hex:"0B0F15"), light=Color(hex:"738198")
            let d=dark.opacity(0.76)
            var outer=Path()
            outer.move(to:P(-104,162))
            outer.addCurve(to:P(-107,-76),control1:P(-127,112),control2:P(-117,-48))
            outer.addLine(to:P(square ? -106:-91,-174));outer.addLine(to:P(square ? 106:91,-174))
            outer.addLine(to:P(107,-76))
            outer.addCurve(to:P(104,162),control1:P(117,-48),control2:P(127,112))
            outer.closeSubpath()
            c.fill(outer,with:.color(body))
            grad(outer,[d,Color.clear,.white.opacity(0.32),.black.opacity(0.47),.white.opacity(0.27),.clear,d],P(-122,0),P(122,0))
            c.stroke(outer,with:.color(.white.opacity(0.31)),lineWidth:1)
            for a:CGFloat in [-1,1]{
                var ear=Path()
                ear.move(to:P(102*a,-92));ear.addCurve(to:P(138*a,-70),control1:P(116*a,-103),control2:P(142*a,-81))
                ear.addQuadCurve(to:P(106*a,-70),control:P(131*a,-66));ear.closeSubpath()
                grad(ear,[body,body,d],P(0,-95),P(0,-68))
                c.stroke(ear,with:.color(.black.opacity(0.47)),lineWidth:1.3)
            }
            let shell=block(-103,-151,206,339,56)
            grad(shell,[light,dark,Color(hex:"222A35"),.black],P(0,-164),P(0,157))
            c.stroke(shell,with:.color(.black),lineWidth:3)
            var glass=Path()
            glass.move(to:P(-100,-64));glass.addLine(to:P(-88,-139))
            glass.addQuadCurve(to:P(88,-139),control:P(0,-169));glass.addLine(to:P(100,-64))
            glass.addQuadCurve(to:P(-100,-64),control:P(0,-84))
            grad(glass,[Color(hex:"0F1622"),Color(hex:"324153"),Color(hex:"1C2532"),dark],P(-78,-126),P(92,-75))
            c.stroke(glass,with:.color(.white.opacity(0.19)),lineWidth:1.2)
            // A soft edge highlight follows the windshield rather than
            // drawing a box across the hood. The footwells have a separate
            // light falloff from the highlights on the upholstery.
            var reflection = c
            reflection.clip(to: glass)
            grad(block(-110,-174,220,122,0),[.clear,.white.opacity(0.13),.white.opacity(0.01),.clear],P(10,-148),P(48,-94))
            for a:CGFloat in [-1,1] {
                let x = a*60
                let well = block(x-34,-59,68,84,20)
                c.fill(well,with:.radialGradient(Gradient(colors:[.black.opacity(0.87),.clear]),center:P(x,-29),startRadius:11,endRadius:43))
                if (rightHand && a>0) || (!rightHand && a<0) {
                    for q:CGFloat in [-11,9] {
                        let pedal = block(x+q-4,-46,q>0 ? 8:16,q>0 ? 17:9,2)
                        grad(pedal,[.black,light.opacity(0.32),.black],P(0,-46),P(0,-31))
                    }
                }
            }
            var dash=Path()
            dash.move(to:P(-99,-63));dash.addQuadCurve(to:P(99,-63),control:P(0,-94));dash.addQuadCurve(to:P(-99,-63),control:P(0,-49))
            grad(dash,[light,.black],P(0,-87),P(0,-54))
            var vent=Path()
            vent.move(to:P(-89,-64));vent.addQuadCurve(to:P(89,-64),control:P(0,-77))
            c.stroke(vent,with:.color(.white.opacity(0.5)),lineWidth:1.2)
            grad(block(-28,-73,56,17,5),[.gray,dark],P(0,-74),P(0,-67))
            c.fill(block(-26,-70,52,12,4),with:.color(Color(hex:"070C13")))
            c.fill(block(-23,-62,26,1,1),with:.color(Color(hex:"89DDFF")))
            let x:CGFloat=rightHand ? 60:-60
            c.stroke(oval(x,-61,34,32),with:.color(.black),lineWidth:6)
            c.stroke(oval(x,-61,38,36),with:.color(.white.opacity(0.42)),lineWidth:1.3)
            c.fill(block(x-16,-64,32,8,4),with:.color(Color(hex:"37404F")))
            c.fill(oval(x,-60,14,14),with:.color(.black))
            let console=block(-18,-45,36,110,11)
            grad(console,[light.opacity(0.58),dark,light.opacity(0.31),dark],P(-17,0),P(18,0))
            c.stroke(console,with:.color(.white.opacity(0.21)),lineWidth:0.9)
            for a:CGFloat in [-8,8]{
                c.fill(oval(a,-7,13,13),with:.color(.black))
                c.stroke(oval(a,-7,14,14),with:.color(.white.opacity(0.38)),lineWidth:1)
            }
            grad(block(-15,8,30,46,8),[Color(hex:"3A414D"),dark],P(0,8),P(0,52))
            func cushion(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat){
                let a=x-w*0.5,b=y-h*0.5
                var rect = Path()
                rect.move(to:P(x,b+1))
                for side:CGFloat in [1,-1] {
                    let s = side*w
                    rect.addCurve(to:P(x+s*0.49,b+h*0.32),
                                  control1:P(x+s*0.41,b-2),control2:P(x+s*0.52,b+2))
                    rect.addCurve(to:P(x+s*0.46,b+h*0.78),
                                  control1:P(x+s*0.45,b+h*0.55),control2:P(x+s*0.52,b+h*0.68))
                    rect.addQuadCurve(to:P(x,b+h),control:P(x+s*0.39,b+h*1.04))
                    if side>0 {
                        rect.addLine(to:P(x,b+1))
                    }
                }
                rect.closeSubpath()
                c.fill(block(a-2,b+1,w+4,h+5,17),with:.color(.black.opacity(0.8)))
                c.fill(rect,with:.color(seat))
                grad(rect,[.black.opacity(0.1),.white.opacity(0.27),.black.opacity(0.14),.black.opacity(0.28),.clear,.white.opacity(0.15),.black.opacity(0.39)],P(a,b),P(a+w,b))
                grad(rect,[.white.opacity(0.16),.clear,d],P(x,b),P(x,b+h))
                c.stroke(rect,with:.color(.white.opacity(0.19)),lineWidth:0.8)
                let inset=block(a+9,b+5,w-18,h-20,9)
                c.stroke(inset,with:.color(.black.opacity(0.31)),lineWidth:1.2)
                c.stroke(inset,with:.color(.white.opacity(0.33)),style:.init(lineWidth:0.7,dash:[1.4,1.9]))
                for side:CGFloat in [-1,1] {
                    let edge=x+side*w*0.288
                    var bolster=Path()
                    bolster.move(to:P(edge,b+5))
                    bolster.addCurve(to:P(edge+side*2,b+h-13),control1:P(edge+side*4,b+13),control2:P(edge-side*4,b+h*0.56))
                    c.stroke(bolster,with:.linearGradient(.init(colors:[.clear,.black.opacity(0.42),.black.opacity(0.11)]),startPoint:P(0,b+4),endPoint:P(0,b+h-9)),style:.init(lineWidth:2,lineCap:.round))
                }
                for i in [0.30,0.49] {
                    let by=b+i*h
                    var seam=Path()
                    seam.move(to:P(x-w*0.265,by))
                    seam.addQuadCurve(to:P(x+w*0.265,by),control:P(x,by-5))
                    c.stroke(seam,with:.color(.black.opacity(0.17)),lineWidth:1)
                }
                let back=block(a+1,b+h-19,w-2,23,9)
                c.fill(back,with:.color(seat));grad(back,[.white.opacity(0.35),.clear,.black.opacity(0.54)],P(0,b+h-20),P(0,b+h+4))
                let head=block(x-w*0.246,b+h-18,w*0.492,18,7)
                c.fill(head,with:.color(seat))
                grad(head,[.white.opacity(0.34),.clear,.black.opacity(0.41)],P(x,b+h-19),P(x,b+h))
                c.stroke(head,with:.color(.black.opacity(0.48)),lineWidth:1)
            }
            cushion(-58,9,65,68);cushion(58,9,65,68)
            cushion(-60,95,61,62);cushion(60,95,61,62)
            cushion(0,96,55,59)
            for a:CGFloat in [-1,1] {
                let x = a*99-3
                for y:CGFloat in [-35,65] {
                    let trim=block(x,y,6,67,3)
                    grad(trim,[light.opacity(0.55),.black],P(0,y),P(0,y+65))
                }
            }
        }
        .mask(LinearGradient(stops:[.init(color:.clear,location:0),.init(color:.black,location:0.08),
                                     .init(color:.black,location:0.91),.init(color:.clear,location:1)],
                              startPoint:.top,endPoint:.bottom))
        .accessibilityHidden(true)
    }
}
