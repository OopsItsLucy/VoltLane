import MapKit
import SwiftUI

extension Telemetry {
    func coordinate(_ key: Entity) -> CLLocationCoordinate2D? {
        guard [.map, .destination].contains(key), let item = self[key], item.valid,
            let lat = number(item.attributes["latitude"]), let lng = number(item.attributes["longitude"]),
            (-90...90).contains(lat), (-180...180).contains(lng), lat != 0 || lng != 0
        else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lng)
    }
    var routeETA: String? {
        if let date = timestamp(text(.arrival)) { return timeLabel(date) }
        guard let n = val(.arrival), n >= 0, let u = self[.arrival]?.unit else { return nil }
        if u == "min" || u == "minutes" { return amount(n, "min") }
        if u == "s" { return amount(n / 60, "min") }
        if u == "h" { return amount(n * 60, "min") }
        return nil
    }
}
struct MediaPanel: View {
    @EnvironmentObject var g: Garage
    @ViewState private var pin: Entity = .map
    var body: some View {
        let v = g.vehicle
        let loc = v.coordinate(.map)
        let route = v.coordinate(.destination)
        let visible = g.showMap || !g.look.hideLocation
        let actual = pin == .destination || loc == nil ? Entity.destination : .map
        let position = v.coordinate(actual)
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Subhead(L("Standort"))
                Spacer(minLength: 4)
                if visible && g.look.hideLocation {
                    CircleTool("eye.slash", L("Karte ausblenden"), size: 37) { g.showMap = false }
                }
            }
            if loc == nil && route == nil {
                Hint(
                    v.isDemo
                        ? L("Zum Schutz deiner Privatsphäre verwendet die Demo keine echte Position.")
                        : L("Das Auto hat für diese Verbindung keinen Standort gemeldet."), "location.slash")
            } else if !visible {
                Hint(
                    L("Der Standort bleibt verdeckt. Erst beim Öffnen lädt Apple Karten den Kartenausschnitt."),
                    "eye.slash")
                Primary(L("Karte anzeigen"), "map", quiet: true) { g.showMap = true }
            } else if let position {
                if route != nil && loc != nil {
                    HStack(spacing: 16) {
                        StripeButton(L("Fahrzeug")) { pin = .map }
                        StripeButton(L("Ziel")) { pin = .destination }
                    }
                }
                Map(
                    initialPosition: .region(
                        MKCoordinateRegion(center: position, latitudinalMeters: 900, longitudinalMeters: 900)),
                    interactionModes: [.pan, .zoom]
                ) {
                    Marker(
                        actual == .map ? g.vehicleTitle : L("Ziel"),
                        systemImage: actual == .map ? "car.fill" : "flag.fill", coordinate: position
                    ).tint(g.color)
                }.mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll, showsTraffic: false))
                    .frame(height: 210).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)).id(actual)
                if let time = v[actual]?.updated {
                    Hint(L("Letzte Meldung · ") + timeLabel(time, includeDate: true), "clock")
                }
                Button {
                    let item: MKMapItem
                    #if compiler(>=6.2)
                    if #available(macOS 26, iOS 26, *) {
                        item = MKMapItem(
                            location: CLLocation(latitude: position.latitude, longitude: position.longitude),
                            address: nil)
                    } else {
                        item = MKMapItem(placemark: MKPlacemark(coordinate: position))
                    }
                    #else
                    item = MKMapItem(placemark: MKPlacemark(coordinate: position))
                    #endif
                    item.name = actual == .map ? g.vehicleTitle : L("Ziel")
                    item.openInMaps()
                } label: {
                    Label(L("In Apple Karten öffnen"), systemImage: "arrow.up.right.square").font(.sf(14, .medium))
                        .foregroundStyle(g.color)
                }
            }
            if v.km(.tripDistance) != nil || v.routeETA != nil {
                Figures([(L("Zum Ziel"), amount(v.km(.tripDistance), "km", 1)), (L("Ankunft"), v.routeETA ?? "–")])
                if timestamp(v.text(.arrival))?.timeIntervalSinceNow ?? 0 <= 0 {
                    Hint(L("Die Route kann von einer früheren Fahrt stammen."))
                }
            }
        }
        Hairline()
        // Location stays with the explicit Fleet permission. Playback is
        // independent and can come from the nearby vehicle in a tunnel.
        let playback = g.visibleCar
        if let state = playback[.media], state.valid {
            let artist = state.attributes["media_artist"] as? String
            let title = state.attributes["media_title"] as? String
            let playing = state.state.lowercased() == "playing"
            VStack(spacing: 18) {
                HStack(spacing: 15) {
                    ZStack {
                        LinearGradient(
                            colors: [g.color.opacity(0.35), g.color.opacity(0.055)], startPoint: .topLeading,
                            endPoint: .bottomTrailing)
                        Image(systemName: playing ? "waveform" : "music.note").font(.sf(26, .medium)).foregroundStyle(
                            g.color)
                    }.frame(width: 58, height: 58).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(String((title?.nonBlank ?? L("Audioplayer")).prefix(100))).font(.sf(18, .semibold))
                            .lineLimit(2)
                        Text(String((artist?.nonBlank ?? (playing ? L("Wiedergabe") : L("Pausiert"))).prefix(110)))
                            .font(
                                .sf(14)
                            ).foregroundStyle(Color.textSoft).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 26) {
                    CircleTool("backward.end.fill", L("Zurück"), size: 47) { g.request(.previous) }.disabled(
                        !g.can(.previous))
                    CircleTool(
                        playing ? "pause.fill" : "play.fill", playing ? L("Pause") : L("Abspielen"), selected: true,
                        size: 63
                    ) { g.request(.play) }.disabled(!g.can(.play))
                    CircleTool("forward.end.fill", L("Weiter"), size: 47) { g.request(.next) }.disabled(!g.can(.next))
                }
            }
            if let volume = playback.adjuster(.media) { Adjust(key: .media, name: L("Lautstärke"), knob: volume) }
        } else {
            Subhead(L("Wiedergabe"))
            Hint(
                L(
                    "Sobald das Fahrzeug Medieninformationen bereitstellt, erscheinen hier Titel und aktive Bedienelemente."
                ),
                "music.note")
        }
    }
}
