import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct WheelPanel: View {
    @EnvironmentObject private var g: Garage
    var body: some View {
        VStack(spacing: 10) {
            Button {
                g.overlay = .wheelEditor
            } label: {
                HStack(spacing: 13) {
                    WheelGlyph(design: g.shownWheels, tint: g.shownRimTint).equatable().frame(width: 62, height: 62)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("Felgenstudio")).font(.sf(16, .semibold))
                        Text(g.shownWheels.title).font(.sf(13)).foregroundStyle(Color.textSoft)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "photo.badge.plus").foregroundStyle(g.color)
                    Image(systemName: "chevron.right").font(.sf(12, .bold)).foregroundStyle(Color.hint)
                }.padding(.horizontal, 15).padding(.vertical, 10).contentShape(Rectangle())
                    .laneGlass(.action, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
            }.buttonStyle(SpringPress()).accessibilityIdentifier("wheel.open")
            if g.look.wheelModel.style != .standard || g.look.wheels != WheelStyle.standard.tint {
                Button {
                    g.restoreFactoryWheels()
                    g.camera(.rim)
                } label: {
                    Label(L("Serienfelgen") + " · " + L("Zurücksetzen"), systemImage: "arrow.counterclockwise")
                        .font(.sf(14, .semibold)).foregroundStyle(g.color).frame(minHeight: 40)
                }.buttonStyle(SpringPress()).accessibilityIdentifier("wheel.factory")
            }
            if g.isFleet {
                Button {
                    g.overlay = .designEditor
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "car.side.and.signal.meter").foregroundStyle(g.color)
                        Text(L("Von Tesla übernehmen")).font(.sf(15, .semibold))
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.sf(12, .bold)).foregroundStyle(Color.hint)
                    }.padding(.horizontal, 13).frame(minHeight: 46).contentShape(Rectangle())
                }.buttonStyle(SpringPress()).accessibilityIdentifier("design.open")
            }
        }
    }
}

private struct WheelCatalog: View {
    @EnvironmentObject private var g: Garage
    @ViewState private var filter = 0
    var selected: WheelStyle
    let choose: (WheelStyle) -> Void
    private var grid: [GridItem] { [GridItem(.adaptive(minimum: 91, maximum: 152), spacing: 9)] }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Choices(labels: [L("Alle"), "18″", "19″", "20″", "21″", "22″"], selected: filter) { filter = $0 }
            group("Model 3   ·   2017 – 2023", WheelStyle.classic)
            group("Model 3   ·   2024 +", WheelStyle.refresh)
            group("Model Y   ·   2020 – 2025", WheelStyle.originalY)
            group("Model Y   ·   Juniper", WheelStyle.refreshY)
            group("Model S", WheelStyle.modelS)
            group("Model X", WheelStyle.modelX)
            group("Cybertruck", WheelStyle.truck)
            group("VoltLane", [.turbine13])
            Text(L("Die Modelle sind für die Vorschau nachgebildet.")).font(.sf(12)).foregroundStyle(Color.hint)
        }
    }
    @ViewBuilder private func group(_ name: String, _ styles: [WheelStyle]) -> some View {
        let options = styles.filter { filter == 0 || $0.inches == filter + 17 }
        if !options.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Eyebrow(name)
                LazyVGrid(columns: grid, spacing: 9) {
                    ForEach(options) { style in
                        let picked = style == selected
                        let design = WheelDesign(style)
                        Button {
                            choose(style)
                        } label: {
                            VStack(spacing: 6) {
                                WheelGlyph(design: design, tint: style.tint).equatable().frame(width: 63, height: 63)
                                Text(style.title).font(.sf(13, .semibold)).lineLimit(1).minimumScaleFactor(0.68)
                                Text(style == .standard ? "3D" : "\(style.inches)″")
                                    .font(.sf(11, .medium)).foregroundStyle(picked ? g.color : Color.textSoft)
                            }
                            .frame(maxWidth: .infinity).padding(.horizontal, 4).padding(.vertical, 11)
                            .background(
                                picked ? g.color.opacity(0.11) : .white.opacity(0.048),
                                in: RoundedRectangle(cornerRadius: 19)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 19).strokeBorder(
                                    picked ? g.color.opacity(0.9) : .white.opacity(0.06), lineWidth: picked ? 1.6 : 1)
                            )
                            .overlay(alignment: .topTrailing) {
                                if picked {
                                    Image(systemName: "checkmark.circle.fill").font(.sf(15, .bold)).foregroundStyle(
                                        g.color
                                    ).padding(6)
                                }
                            }
                        }
                        .buttonStyle(SpringPress()).accessibilityIdentifier("wheel.style." + style.rawValue)
                        .accessibilityLabel(design.title).accessibilityAddTraits(picked ? .isSelected : [])
                    }
                }
            }
        }
    }
}

struct WheelWorkshop: View {
    @EnvironmentObject private var g: Garage
    let original: Look
    @ViewState private var mode: Int
    @ViewState private var closeUp = true
    @ViewState private var catalog: WheelDesign
    @ViewState private var rimTint: String
    @ViewState private var photo: WheelDesign
    @ViewState private var photoTint: String
    @ViewState private var photoItem: PhotosPickerItem?
    @ViewState private var choosing = false
    @ViewState private var exporting = false
    @ViewState private var brakeTint: String?
    @ViewState private var sourceTint: String
    @ViewState private var photoWork: Task<Void, Never>?
    @ViewState private var pending = false
    @ViewState private var errorText = ""
    @ViewState private var sample: WheelImage?
    @ViewState private var analysis = WheelCrop()
    @ViewState private var initial = WheelCrop()
    @ViewState private var corrected: WheelCrop?
    @ViewState private var uncertain = false
    @ViewState private var cropOpen = false

    init(original: Look) {
        self.original = original
        let stored = original.wheelModel
        let custom = stored.style == .photo
        _mode = ViewState(initialValue: custom ? 1 : 0)
        _catalog = ViewState(initialValue: custom ? WheelDesign() : stored)
        _rimTint = ViewState(initialValue: custom ? WheelStyle.standard.tint : original.wheels)
        _photo = ViewState(initialValue: custom ? stored : WheelDesign(.photo))
        _photoTint = ViewState(initialValue: original.wheels)
        _brakeTint = ViewState(initialValue: original.calipers)
        _sourceTint = ViewState(initialValue: original.wheels)
    }

    private var current: WheelDesign { mode == 0 ? catalog : photo }
    private var ready: Bool {
        current.valid && (mode == 0 || (!pending && (sample == nil || corrected == analysis)))
    }
    private var preview: Look {
        var next = original
        next.calipers = brakeTint
        if current.valid {
            next.wheelModel = current
            next.wheels = mode == 0 ? rimTint : photoTint
        }
        return next
    }

    var body: some View {
        WorkshopLayout(title: L("Felgenstudio"), look: preview, closeUp: $closeUp, canSave: ready, action: apply) {
            Choices(labels: [L("Serienfelgen"), L("Aus Foto")], selected: mode) { mode = $0 }
            if current.valid {
                finish
                BrakeSwatches(calipers: $brakeTint)
            }
            if mode == 0 {
                WheelCatalog(selected: catalog.style) { next in
                    catalog = WheelDesign(next)
                    rimTint = next == original.wheelModel.style ? original.wheels : next.tint
                }
            } else {
                photoControls
            }
        }
        .fileExporter(
            isPresented: $exporting, document: WheelProfile(photo, tint: photoTint),
            contentType: .json, defaultFilename: "VoltLane-Rim.json"
        ) { result in
            if case .failure(let issue) = result, (issue as NSError).code != NSUserCancelledError {
                errorText = L("Die Felge konnte nicht gesichert werden.")
            }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.image, .json]) { result in
            if case .success(let url) = result {
                let profile = url.pathExtension.lowercased() == "json"
                importImage(profile: profile) {
                    try await Task.detached(priority: .userInitiated) {
                        try WheelImage.localData(url, maxBytes: profile ? WheelProfile.maxBytes : 30 * 1024 * 1024)
                    }.value
                }
            } else if case .failure(let issue) = result, (issue as NSError).code != NSUserCancelledError {
                errorText = L("Das Bild konnte nicht geöffnet werden.")
            }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            importImage {
                guard let data = try await item.loadTransferable(type: Data.self) else { throw WheelImage.Invalid.file }
                return data
            }
        }
        .task(id: analysis) { await updateProfile() }
        .onDisappear {
            photoWork?.cancel()
            photoWork = nil
        }
    }

    private var finish: some View {
        let tint = mode == 0 ? $rimTint : $photoTint
        return HStack(spacing: 6) {
            Text(current.title).font(.sf(15, .semibold)).lineLimit(2).minimumScaleFactor(0.82)
                .accessibilityIdentifier("wheel.selection")
            Spacer(minLength: 0)
            let colors = Look.rims + [(L("Original"), mode == 0 ? current.style.tint : sourceTint)]
            ForEach(colors.indices, id: \.self) { i in
                let color = colors[i]
                if !colors[..<i].contains(where: { $0.1 == color.1 }) {
                    Button {
                        tint.wrappedValue = color.1
                    } label: {
                        Circle().fill(Color(hex: color.1))
                            .overlay(Circle().strokeBorder(.white.opacity(0.2)))
                            .padding(3).overlay(
                                Circle().strokeBorder(tint.wrappedValue == color.1 ? g.color : .clear, lineWidth: 2)
                            )
                            .frame(width: 30, height: 30).frame(minWidth: 32, minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(color.0)
                        .accessibilityAddTraits(tint.wrappedValue == color.1 ? .isSelected : [])
                }
            }
        }
    }
    @ViewBuilder private var photoControls: some View {
        if sample == nil && !photo.valid {
            Text(L("Nimm ein einzelnes Rad möglichst von vorn auf. Die ganze Felge sollte gut ausgeleuchtet sein."))
                .font(.sf(15)).foregroundStyle(Color.textSoft).fixedSize(horizontal: false, vertical: true)
        }
        let accent = g.color
        HStack(spacing: 10) {
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label(L("Fotos"), systemImage: "photo.on.rectangle")
                    .font(.sf(15, .semibold)).frame(maxWidth: .infinity, minHeight: 47)
                    .foregroundStyle(Color.ink).background(accent, in: RoundedRectangle(cornerRadius: 16))
            }.buttonStyle(.plain).accessibilityIdentifier("wheel.photoPicker")
            Button {
                choosing = true
            } label: {
                Label(L("Dateien"), systemImage: "folder")
                    .font(.sf(15, .semibold)).frame(maxWidth: .infinity, minHeight: 47)
                    .laneGlass(.action, in: RoundedRectangle(cornerRadius: 16))
            }.buttonStyle(.plain).accessibilityIdentifier("wheel.file")
        }.disabled(pending)
        if !pending && sample == nil && !photo.valid {
            Text(L("Unter Dateien kannst du auch eine VoltLane-Felge als JSON öffnen."))
                .font(.sf(13)).foregroundStyle(Color.textSoft).fixedSize(horizontal: false, vertical: true)
        }
        if pending {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(L("Analysiere die Felge …")).font(.sf(14))
            }
        }
        if !errorText.isEmpty {
            Text(errorText).font(.sf(14)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
        if let sample {
            if uncertain {
                Text(L("Bitte prüfe den Rand und die Speichen in der Vorschau.")).font(.sf(14)).foregroundStyle(
                    Color.textSoft
                )
                .fixedSize(horizontal: false, vertical: true)
            }
            WheelCropEditor(sample: sample, analysis: $analysis, initial: initial, opened: $cropOpen)
        }
        if photo.shape != nil {
            if !photo.valid {
                Text(L("Kein durchgehendes Profil. Passe die Kontur an.")).font(.sf(14)).foregroundStyle(.orange)
            }
            WheelAdjustments(model: $photo)
            Button {
                exporting = true
            } label: {
                Label(L("Felge exportieren"), systemImage: "square.and.arrow.up")
                    .font(.sf(15, .semibold)).frame(maxWidth: .infinity, minHeight: 46)
                    .laneGlass(.action, in: RoundedRectangle(cornerRadius: 16))
            }.buttonStyle(.plain).disabled(!ready).accessibilityIdentifier("wheel.export")
        }
        Text(
            L(
                "VoltLane berechnet die Form lokal. Gespeichert und synchronisiert wird nur das angenäherte Design. Tiefe und Farbe kannst du ändern."
            )
        )
        .font(.sf(13)).foregroundStyle(Color.textSoft).fixedSize(horizontal: false, vertical: true)
    }

    private func apply() {
        guard ready else { return }
        var next = g.look
        if brakeTint != original.calipers { next.calipers = brakeTint }
        next.wheelModel = current
        next.wheels = mode == 0 ? rimTint : photoTint
        g.look = next
        g.camera(.rim)
    }
    private func importImage(profile: Bool = false, _ load: @escaping () async throws -> Data) {
        photoWork?.cancel()
        errorText = ""
        pending = true
        photoWork = Task {
            defer { if !Task.isCancelled { pending = false } }
            do {
                let data = try await load()
                try Task.checkCancellation()
                if profile {
                    let file = try WheelProfile.decode(data)
                    sample = nil
                    corrected = nil
                    cropOpen = false
                    uncertain = false
                    photo = file.wheel
                    photoTint = file.tint
                    sourceTint = file.tint
                    closeUp = true
                    return
                }
                let result = try await Task.detached(priority: .userInitiated) { try WheelCrop.scan(data) }.value
                try Task.checkCancellation()
                sample = result.0
                initial = result.1
                analysis = result.1
                photo = WheelDesign(.photo, shape: result.2)
                corrected = result.1
                sourceTint = result.0.tint(result.1.fit)
                photoTint = sourceTint
                uncertain = result.3
                cropOpen = result.3 || result.2 == nil
                closeUp = true
                if result.2 == nil { errorText = L("Prüfe den Ausschnitt oder wähle ein anderes Bild.") }
            } catch {
                if !Task.isCancelled {
                    errorText =
                        profile
                        ? L("Wähle eine gültige VoltLane-Felgendatei.") : L("Das Bild konnte nicht geöffnet werden.")
                }
            }
        }
    }
    private func updateProfile() async {
        guard let sample, analysis != corrected else { return }
        let input = analysis
        do {
            try await Task.sleep(nanoseconds: 110_000_000)
            let profile = try await Task.detached(priority: .userInitiated) {
                try sample.profile(input.fit, count: input.count)
            }.value
            guard !Task.isCancelled, input == analysis, self.sample != nil else { return }
            photo.shape = profile
            corrected = input
            errorText = ""
        } catch {
            if !Task.isCancelled && input == analysis && self.sample != nil {
                corrected = nil
                errorText = L("Prüfe den Ausschnitt oder wähle ein anderes Bild.")
            }
        }
    }
}
