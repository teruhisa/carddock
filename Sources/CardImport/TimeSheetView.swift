import SwiftUI
import UniformTypeIdentifiers
import CardImportCore

/// "Adjust camera clock": reference media, stepper, time-zone guess, target zone,
/// zero-setup local phone photo drag-and-drop anchor, optional Google Photos anchor, and video shift toggle.
struct TimeSheetView: View {
    @Bindable var app: AppController
    @Bindable var model: ImportSessionModel
    @State private var refIndex = 0
    @State private var snapshot: (offset: TimeInterval, anchor: TimeAnchor?, localURL: URL?, zone: TimeZone, shiftVideos: Bool)?
    @State private var refImage: NSImage?
    @State private var phoneImage: NSImage?
    @State private var dropTargeted = false
    @State private var localAnchorError: String?

    private var photos: [MediaItem] { model.importItems.filter { $0.kind == .photo } }
    private var videos: [MediaItem] { model.importItems.filter { $0.kind == .video } }
    private var references: [MediaItem] { !photos.isEmpty ? photos : videos }

    var body: some View {
        let list = references
        let safeIndex = list.indices.contains(refIndex) ? refIndex : 0
        VStack(alignment: .leading, spacing: 12) {
            Text("Adjust camera clock").font(.system(size: 14, weight: .semibold))
            if list.indices.contains(safeIndex) {
                let ref = list[safeIndex]
                reference(ref, index: safeIndex, count: list.count)
                stepperRow
                zoneRow(at: ref.captureDate)
                if !videos.isEmpty {
                    Toggle("Also adjust capture dates on \(Fmt.plural(videos.count, "selected video"))",
                           isOn: $model.shiftVideoTimestamps)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                }
                anchorBox(ref)
                Text(scopeCaption)
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("No files are selected.").foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { restore(); close() }
                    .keyboardShortcut(.cancelAction)
                Button(model.photoOffset == 0 ? "Apply (off)" : "Apply \(TimeOffsetAdvisor.format(model.photoOffset))") {
                    app.updatePreferences { $0.shiftVideoTimestamps = model.shiftVideoTimestamps }
                    close()
                }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            snapshot = (model.photoOffset, model.anchor, model.anchorLocalPhotoURL, model.targetTimeZone, model.shiftVideoTimestamps)
            if let a = model.anchor, let i = references.firstIndex(where: { $0.id == a.cameraItemID }) { refIndex = i }
        }
    }

    private var scopeCaption: String {
        if photos.isEmpty && !videos.isEmpty && !model.shiftVideoTimestamps {
            return "Turn on “Also adjust capture dates on selected videos” above to shift these videos."
        }
        var targets: [String] = []
        if !photos.isEmpty { targets.append(Fmt.plural(photos.count, "selected photo")) }
        if !videos.isEmpty && model.shiftVideoTimestamps { targets.append(Fmt.plural(videos.count, "selected video")) }
        let targetText = targets.isEmpty ? "selected copies" : targets.joined(separator: " and ")
        return "Applies to \(targetText). Written to copied files only — originals on your card are never changed."
    }

    private func close() {
        app.cancelGooglePick()
        app.showTimeSheet = false
    }

    private func restore() {
        guard let s = snapshot else { return }
        model.targetTimeZone = s.zone
        model.shiftVideoTimestamps = s.shiftVideos
        if let a = s.anchor { model.setAnchor(cameraItemID: a.cameraItemID, phoneDate: a.phoneDate, localPhotoURL: s.localURL) }
        else { model.setManualOffset(s.offset) }
    }

    // MARK: Reference

    private func reference(_ ref: MediaItem, index: Int, count: Int) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.2))
                if let refImage {
                    Image(nsImage: refImage).resizable().scaledToFill()
                } else {
                    Image(systemName: ref.kind == .video ? "film" : "photo")
                        .font(.largeTitle).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                label("REFERENCE")
            }
            .frame(width: 180, height: 120)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .task(id: ref.id) {
                refImage = nil
                let loaded: NSImage?
                if ref.kind == .photo {
                    loaded = await Thumbnails.shared.load(ref.url, maxPixel: 480)
                } else {
                    loaded = await Thumbnails.shared.loadVideo(ref, maxPixel: 480)
                }
                guard !Task.isCancelled else { return }
                refImage = loaded
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(ref.url.lastPathComponent).fontWeight(.semibold)
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 2) {
                    GridRow {
                        Text("Camera time").foregroundStyle(.secondary)
                        Text(Fmt.dateTime(ref.captureDate, model.cameraReadTimeZone))
                    }
                    GridRow {
                        Text("Corrected").foregroundStyle(.secondary)
                        Text(Fmt.dateTime(ref.captureDate.addingTimeInterval(model.photoOffset), model.cameraReadTimeZone))
                            .foregroundStyle(Color.accentColor).fontWeight(.semibold)
                    }
                }
                .font(.caption).monospacedDigit()
                HStack(spacing: 6) {
                    Button("‹") { refIndex = (index - 1 + count) % max(count, 1) }
                        .disabled(count <= 1)
                    Text("Shot \(index + 1) of \(count)").font(.caption).foregroundStyle(.secondary)
                    Button("›") { refIndex = (index + 1) % max(count, 1) }
                        .disabled(count <= 1)
                }
                .controlSize(.small)
                Text("Choose a recognizable shot, such as a sign, landmark, or clock, to compare against.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func label(_ s: String) -> some View {
        Text(s).font(.system(size: 10, weight: .bold)).kerning(0.4).foregroundStyle(.white)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.55)))
            .padding(6)
    }

    // MARK: Offset controls

    private var stepperRow: some View {
        HStack(spacing: 6) {
            Button("−1h") { nudge(-3600) }
            Button("−1m") { nudge(-60) }
            Text(TimeOffsetAdvisor.format(model.photoOffset)).fontWeight(.semibold).monospacedDigit().frame(minWidth: 62)
            Button("+1m") { nudge(60) }
            Button("+1h") { nudge(3600) }
            Spacer()
            if let sug = model.suggestedOffset, abs(sug - model.photoOffset) > 0.5 {
                Button("Time-zone guess \(TimeOffsetAdvisor.format(sug))") { model.setManualOffset(sug) }
            }
            if model.photoOffset != 0 || model.anchor != nil {
                Button("Reset") { model.setManualOffset(0) }
            }
        }
        .controlSize(.small)
    }

    private func nudge(_ seconds: TimeInterval) {
        model.setManualOffset(((model.photoOffset + seconds) / 60).rounded() * 60)
    }

    private struct ZoneOption: Identifiable {
        let id: String
        let label: String
    }

    private func zoneRow(at date: Date) -> some View {
        HStack(spacing: 8) {
            Text("Shots were taken in:").font(.caption)
            Picker("", selection: Binding(get: { model.targetTimeZone.identifier }, set: { id in
                guard let tz = TimeZone(identifier: id) else { return }
                model.targetTimeZone = tz
                if let a = model.anchor {
                    model.setAnchor(cameraItemID: a.cameraItemID, phoneDate: a.phoneDate, localPhotoURL: model.anchorLocalPhotoURL)
                }
            })) {
                ForEach(Self.zoneOptions(at: date)) { option in
                    Text(option.label).tag(option.id)
                }
            }
            .labelsHidden()
            .controlSize(.small)
            Spacer()
        }
    }

    private static let knownZones: [(id: String, tz: TimeZone?)] = {
        var ids = TimeZone.knownTimeZoneIdentifiers
        if !ids.contains(TimeZone.current.identifier) { ids.append(TimeZone.current.identifier) }
        return ids.sorted().map { ($0, TimeZone(identifier: $0)) }
    }()

    @MainActor
    private static var zoneOptionsCache: [Int: [ZoneOption]] = [:]

    @MainActor
    private static func zoneOptions(at date: Date) -> [ZoneOption] {
        let bucket = Int(floor(date.timeIntervalSince1970 / 900))
        if let cached = zoneOptionsCache[bucket] { return cached }
        let options = knownZones.map { entry in
            ZoneOption(id: entry.id, label: entry.tz.map { Fmt.zoneLabel($0, at: date) } ?? entry.id)
        }
        if zoneOptionsCache.count >= 32 { zoneOptionsCache.removeAll(keepingCapacity: true) }
        zoneOptionsCache[bucket] = options
        return options
    }

    // MARK: Phone photo anchor (Local drop/picker + optional Google Photos)

    @ViewBuilder private func anchorBox(_ ref: MediaItem) -> some View {
        if let a = model.anchor {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "iphone.gen3").foregroundStyle(.green)
                    Text("Anchored to phone photo").font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Button("Choose Photo…") { pickLocalPhoto(for: ref) }
                    if app.googleConfig != nil {
                        Button("Google Photos") { pickGoogle(ref) }.disabled(app.googleBusy)
                    }
                    Button("Remove") { model.setManualOffset(model.photoOffset) }
                }
                .controlSize(.small)

                HStack(spacing: 10) {
                    if let url = model.anchorLocalPhotoURL {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.2))
                            if let phoneImage {
                                Image(nsImage: phoneImage).resizable().scaledToFill()
                            } else {
                                Image(systemName: "photo").foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 72, height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .task(id: url) {
                            phoneImage = await Thumbnails.shared.load(url, maxPixel: 240)
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Camera \(Fmt.dateTime(a.cameraDate, model.cameraReadTimeZone))").font(.caption).foregroundStyle(.secondary)
                        Text("Phone  \(Fmt.dateTime(a.phoneDate, model.targetTimeZone))").font(.caption).foregroundStyle(.secondary)
                        Text("= \(TimeOffsetAdvisor.format(model.photoOffset))").font(.system(size: 15, weight: .semibold)).foregroundStyle(.green)
                    }
                    .monospacedDigit()
                }
                status
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.green.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.green))
            .onDrop(of: [.fileURL, .image], isTargeted: $dropTargeted) { providers in
                handleDrop(providers, for: ref)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "iphone.gen3").foregroundStyle(Color.accentColor)
                    Text("Sync automatically with a phone photo").font(.system(size: 12.5, weight: .semibold))
                    Text("no account needed").font(.caption).foregroundStyle(.secondary)
                }
                Text("Drag and drop any phone photo of the same moment here (from AirDrop, Finder, or Apple Photos) to calculate the exact clock difference.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("Choose Phone Photo…") { pickLocalPhoto(for: ref) }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                    if app.googleConfig != nil {
                        if app.googleBusy {
                            ProgressView().controlSize(.small)
                            Button("Stop") { app.cancelGooglePick() }.controlSize(.small)
                        } else {
                            Button(app.googleConnected ? "Google Photos…" : "Connect Google Photos…") { pickGoogle(ref) }
                                .controlSize(.small)
                        }
                    }
                    Spacer()
                }
                status
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(dropTargeted ? Color.accentColor.opacity(0.12) : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(
                style: StrokeStyle(lineWidth: dropTargeted ? 2 : 1, dash: [4])
            ).foregroundStyle(dropTargeted ? Color.accentColor : Color.secondary.opacity(0.5)))
            .onDrop(of: [.fileURL, .image], isTargeted: $dropTargeted) { providers in
                handleDrop(providers, for: ref)
            }
        }
    }

    @ViewBuilder private var status: some View {
        if let err = localAnchorError {
            Text(err).font(.caption).foregroundStyle(.red)
        } else if let s = app.googleStatus {
            Text(s).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func pickLocalPhoto(for ref: MediaItem) {
        localAnchorError = nil
        if let url = app.choosePhonePhoto() {
            applyLocalPhonePhoto(url, for: ref)
        }
        app.showPopover()
    }

    private func handleDrop(_ providers: [NSItemProvider], for ref: MediaItem) -> Bool {
        let fileURLType = UTType.fileURL.identifier
        if let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(fileURLType) }) {
            provider.loadItem(forTypeIdentifier: fileURLType, options: nil) { item, _ in
                guard let url = Self.resolveDroppedURL(item) else { return }
                Task { @MainActor in
                    applyLocalPhonePhoto(url, for: ref)
                }
            }
            return true
        }

        let imageType = UTType.image.identifier
        if let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(imageType) }) {
            provider.loadFileRepresentation(forTypeIdentifier: imageType) { tempURL, _ in
                guard let tempURL, let copiedURL = Self.copyDroppedImage(tempURL) else { return }
                Task { @MainActor in
                    applyLocalPhonePhoto(copiedURL, for: ref)
                }
            }
            return true
        }

        return false
    }

    private nonisolated static func resolveDroppedURL(_ item: (any NSSecureCoding)?) -> URL? {
        if let url = item as? URL { return url }
        if let nsURL = item as? NSURL { return nsURL as URL }
        if let data = item as? Data { return URL(dataRepresentation: data, relativeTo: nil) }
        if let string = item as? String { return URL(string: string) }
        return nil
    }

    private nonisolated static func copyDroppedImage(_ tempURL: URL) -> URL? {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("CardDock-Anchor-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let name = tempURL.lastPathComponent.isEmpty ? "dropped-image" : tempURL.lastPathComponent
            let dest = dir.appendingPathComponent(name)
            try fm.copyItem(at: tempURL, to: dest)
            return dest
        } catch {
            try? fm.removeItem(at: dir)
            return nil
        }
    }

    private func applyLocalPhonePhoto(_ url: URL, for ref: MediaItem) {
        localAnchorError = nil
        guard let phoneDate = PhonePhotoAnchorReader.captureDate(for: url, fallbackTimeZone: model.targetTimeZone) else {
            localAnchorError = "Couldn't read a capture date from “\(url.lastPathComponent)”. Try an original phone photo (JPEG or HEIC)."
            return
        }
        model.setAnchor(cameraItemID: ref.id, phoneDate: phoneDate, localPhotoURL: url)
    }

    private func pickGoogle(_ ref: MediaItem) {
        localAnchorError = nil
        app.chooseFromGooglePhotos(model: model, cameraItemID: ref.id)
    }
}
