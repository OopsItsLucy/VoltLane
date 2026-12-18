import SwiftUI

struct CabinModes: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        let v = g.visibleCar
        if v[.keeper]?.valid == true || v[.overheat]?.valid == true {
            Hairline()
            ForEach(ClimateChoice.allCases, id: \.self) { mode in
                if let state = v[mode.key], state.valid, let options = state.attributes["options"] as? [String] {
                    VStack(alignment: .leading, spacing: 9) {
                        Subhead(mode.title)
                        HStack(spacing: 3) {
                            ForEach(options, id: \.self) { option in
                                let selected = option == state.state
                                let request = Request.setLevel(mode.key, option)
                                Button {
                                    g.request(request)
                                } label: {
                                    Text(mode.label(option) ?? "–").font(.sf(14, .medium)).foregroundStyle(
                                        selected ? g.color : Color.textSoft
                                    )
                                    .frame(maxWidth: .infinity, minHeight: 42)
                                    .background(selected ? g.color.opacity(0.13) : .clear, in: Capsule())
                                    .contentShape(Rectangle())
                                }.buttonStyle(SpringPress()).disabled(!selected && !g.can(request)).allowsHitTesting(
                                    !selected
                                )
                                .accessibilityAddTraits(selected ? .isSelected : [])
                            }
                        }.padding(3).background(Color.white.opacity(0.048), in: Capsule())
                        if mode == .keeper && state.state != "off" {
                            Hint(
                                L("Prüfe den gewählten Modus und die Temperatur direkt im Fahrzeug."),
                                "thermometer.medium")
                        }
                    }
                }
            }
        }
    }
}

struct Pressures: View {
    @EnvironmentObject var g: Garage
    var body: some View {
        let v = g.visibleCar
        if v.hasPressure {
            Hairline()
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Subhead(L("Reifendruck"))
                    Spacer()
                    Button {
                        g.camera(g.shot == .tires ? .rear : .tires)
                    } label: {
                        Label(g.shot == .tires ? L("Zurück") : L("Am Auto"), systemImage: "viewfinder")
                            .font(.sf(14, .medium)).foregroundStyle(g.color).frame(minHeight: 38)
                    }.buttonStyle(SpringPress())
                }
                ForEach([[Wheel.fl, .fr], [.rl, .rr]], id: \.self) { pair in
                    HStack(spacing: 14) {
                        ForEach(pair) { wheel in
                            let warning = v[wheel.key]?.attributes["warning"] as? Bool == true
                            VStack(alignment: .leading, spacing: 4) {
                                Text(wheel.name).font(.sf(12, .medium)).foregroundStyle(Color.textSoft)
                                HStack {
                                    if warning {
                                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(
                                            Color.orange)
                                    }
                                    Text(amount(v.val(wheel.key), "bar", 2)).font(.numerals(21, .medium))
                                        .foregroundStyle(warning ? Color.orange : .white)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                if v.pressureWarning {
                    Hint(
                        L("Reifendruckwarnung vom Fahrzeug. Prüfe die Meldung direkt im Auto."),
                        "exclamationmark.triangle", .orange)
                }
                if !v.isDemo {
                    Hint(
                        v.pressureTime.map { L("Älteste Messung · ") + timeLabel($0, includeDate: true) }
                            ?? L("Zeitpunkt der letzten Messung unbekannt."), "clock")
                }
            }
        }
    }
}
