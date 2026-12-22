import SwiftUI

struct BodyStudio: View {
    @EnvironmentObject private var g:Garage
    @ViewState private var open = false
    private var automatic:Bool { g.studioShell.selection == nil }
    private var current:BodyFit { g.shownBody }
    var body: some View {
        VStack(alignment:.leading, spacing:12) {
            Button {
                open.toggle()
                if open { g.camera(.studio) }
            } label: {
                HStack(spacing:12) {
                    Image(systemName:current.series == .truck ? "truck.pickup.side" :
                            (current.series.isX || current.series.family == "Model Y" ? "suv.side" : "car.side"))
                        .font(.sf(23,.medium)).foregroundStyle(g.color).frame(width:39)
                    VStack(alignment:.leading,spacing:4) {
                        Text(L("Karosserie")).font(.sf(13,.medium)).foregroundStyle(Color.textSoft)
                        Text(current.title).font(.sf(16,.semibold)).lineLimit(2).minimumScaleFactor(0.82)
                    }
                    Spacer(minLength:2)
                    Image(systemName:open ? "chevron.up" : "chevron.down").font(.sf(13,.medium)).foregroundStyle(Color.textSoft)
                }.contentShape(Rectangle()).frame(minHeight:49)
            }.buttonStyle(SpringPress()).accessibilityIdentifier("body.open")
            if open {
                HStack(spacing:4) {
                    if g.inferredBody != nil {
                        option("Auto",automatic,"body.auto") { g.chooseBody(nil) }
                    }
                    ForEach([BodySeries.classic3,.originalY,.refreshS,.refreshX,.truck],id:\.self) { series in
                        let label = series == .truck ? "CT" : String(series.family.suffix(1))
                        option(label,!automatic && current.series.family == series.family,"body.family."+label) {
                            if !automatic && current.series.family == series.family { return }
                            if let original = g.inferredBody, original.series.family == series.family {
                                g.chooseBody(original)
                            } else { g.chooseBody(BodyFit(series:series)) }
                        }.accessibilityLabel(series.family)
                    }
                }
                let choices = BodySeries.allCases.filter { $0.family == current.series.family }
                if choices.count>1 {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:116),spacing:6)],spacing:6) {
                        ForEach(choices,id:\.self) { item in
                            option(item.name,item == current.series,"body.series."+item.rawValue) {
                                g.chooseBody(BodyFit(series:item,edition:item.editions.contains(current.edition) ? current.edition : .base))
                            }
                        }
                    }
                }
                let editions = current.series.editions
                if editions.count>1 {
                    HStack(spacing:6) {
                        ForEach(editions,id:\.rawValue) { variant in
                            option(variant.name,variant == current.edition,"body.edition."+variant.rawValue) {
                                g.chooseBody(BodyFit(series:current.series,edition:variant))
                                if variant != .base { g.camera(.rear) }
                            }
                        }
                    }
                }
                if current.series == .classic3 || current.series == .originalY {
                    Text(L("Mittelkonsole")).font(.sf(13, .medium)).foregroundStyle(Color.textSoft)
                    HStack(spacing: 5) {
                        let choice = g.studioShell.earlyConsole
                        option(L("Auto"), choice == nil, "body.console.auto") { g.studioShell.earlyConsole = nil }
                        option(current.series == .classic3 ? "2017–2020" : "2020", choice == true, "body.console.early") {
                            g.studioShell.earlyConsole = true
                        }
                        option(current.series == .classic3 ? "2021–2023" : "2021–2025", choice == false, "body.console.late") {
                            g.studioShell.earlyConsole = false
                        }
                    }
                }
                if current.series.canFitLip {
                    SwitchLine(L("Carbon-Spoilerlippe"),Binding(get:{g.shownLip},set:{ on in
                        g.studioShell.lip = on
                        g.camera(.rear)
                    }))
                }
                if let original = g.inferredBody, !automatic {
                    Label(original.title,systemImage:"link").font(.sf(12,.medium)).foregroundStyle(Color.textSoft)
                }
                Text(L("Die Vorschau ändert nur das 3D-Modell. Befehle gehen weiterhin an das verbundene Fahrzeug."))
                    .font(.sf(12,.medium)).foregroundStyle(Color.textSoft).fixedSize(horizontal:false,vertical:true)
            }
        }
        .padding(.horizontal,14).padding(.vertical,10)
        .background(.white.opacity(0.045),in:RoundedRectangle(cornerRadius:20,style:.continuous))
        .onChange(of:g.aliasID){ _,_ in open = false }
    }
    private func option(_ title:String,_ selected:Bool,_ id:String,_ action:@escaping ()->Void)->some View {
        Button(action:action) {
            Text(title).font(.sf(14,.semibold)).minimumScaleFactor(0.72).lineLimit(1)
                .foregroundStyle(selected ? Color.ink : Color.white)
                .padding(.horizontal,4).frame(maxWidth:.infinity,minHeight:42)
                .background(selected ? g.highlight : Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:13,style:.continuous))
                .contentShape(Rectangle())
        }.buttonStyle(SpringPress()).accessibilityAddTraits(selected ? .isSelected : []).accessibilityIdentifier(id)
    }
}
