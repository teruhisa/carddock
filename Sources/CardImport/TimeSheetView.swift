import SwiftUI
import CardImportCore

/// "Adjust photo time": reference photo, stepper, time-zone guess, target zone and the Google Photos anchor.
struct TimeSheetView: View {
    @Bindable var app: AppController
    @Bindable var model: ImportSessionModel
    @State private var refIndex = 0
    @State private var snapshot: (offset: TimeInterval, anchor: TimeAnchor?, zone: TimeZone)?
    @State private var refImage: NSImage?

    private var photos: [MediaItem] { model.importItems.filter { $0.kind == .photo } }

    var body: some View {
        let list = photos
        let safeIndex = list.indices.contains(refIndex) ? refIndex : 0
        VStack(alignment: .leading, spacing: 12) {
            Text("Adjust photo time").font(.system(size: 14, weight: .semibold))
            if list.indices.contains(safeIndex) {
                let ref = list[safeIndex]
                reference(ref, index: safeIndex, count: list.count)
                stepperRow
                zoneRow(at: ref.captureDate)
                if app.googleConfig != nil { anchorBox(ref) }
                Text("Applies to \(list.count == 1 ? "the 1 selected photo" : "all \(list.count) selected photos"). It is written to the copies only, and files on the card are never changed.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("No photos are selected.").foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { restore(); close() }
                    .keyboardShortcut(.cancelAction)
                Button(model.photoOffset == 0 ? "Apply (off)" : "Apply \(TimeOffsetAdvisor.format(model.photoOffset))") { close() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            snapshot = (model.photoOffset, model.anchor, model.targetTimeZone)
            if let a = model.anchor, let i = photos.firstIndex(where: { $0.id == a.cameraItemID }) { refIndex = i }
        }
    }

    private func close() {
        app.cancelGooglePick()
        app.showTimeSheet = false
    }

    private func restore() {
        guard let s = snapshot else { return }
        model.targetTimeZone = s.zone
        if let a = s.anchor { model.setAnchor(cameraItemID: a.cameraItemID, phoneDate: a.phoneDate) }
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
                    Image(systemName: "photo").font(.largeTitle).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                label("REFERENCE")
            }
            .frame(width: 180, height: 120)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .task(id: ref.id) {
                refImage = nil
                let loaded = await Thumbnails.shared.load(ref.url, maxPixel: 480)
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
                    Text("Photo \(index + 1) of \(count)").font(.caption).foregroundStyle(.secondary)
                    Button("›") { refIndex = (index + 1) % max(count, 1) }
                        .disabled(count <= 1)
                }
                .controlSize(.small)
                Text("Choose a recognizable shot, such as a sign, a landmark or a clock, to compare against.")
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
            Text("Photos were taken in:").font(.caption)
            Picker("", selection: Binding(get: { model.targetTimeZone.identifier }, set: { id in
                guard let tz = TimeZone(identifier: id) else { return }
                model.targetTimeZone = tz
                if let a = model.anchor { model.setAnchor(cameraItemID: a.cameraItemID, phoneDate: a.phoneDate) }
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

    // MARK: Google Photos anchor

    @ViewBuilder private func anchorBox(_ ref: MediaItem) -> some View {
        if let a = model.anchor {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    gIcon
                    Text("Anchored to a phone photo").font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Button("Change") { pick(ref) }.disabled(app.googleBusy)
                    Button("Remove") { model.setManualOffset(model.photoOffset) }
                }
                .controlSize(.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Camera \(Fmt.dateTime(a.cameraDate, model.cameraReadTimeZone))").font(.caption).foregroundStyle(.secondary)
                    Text("Phone  \(Fmt.dateTime(a.phoneDate, model.targetTimeZone))").font(.caption).foregroundStyle(.secondary)
                    Text("= \(TimeOffsetAdvisor.format(model.photoOffset))").font(.system(size: 15, weight: .semibold)).foregroundStyle(.green)
                }
                .monospacedDigit()
                status
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.green.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.green))
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    gIcon
                    Text("Match with a phone photo").font(.system(size: 12.5, weight: .semibold))
                    if !app.googleConnected { Text("optional").font(.caption).foregroundStyle(.secondary) }
                }
                Text(app.googleConnected
                     ? "Pick a phone photo of the same moment as the reference shot above. Phones set their clocks automatically, so this gives an exact offset."
                     : "Phones set their clocks automatically. Link Google Photos, pick a phone shot of the same moment, and the offset is calculated for you.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("Look for a photo around \(Fmt.dateTime(ref.captureDate.addingTimeInterval(model.photoOffset), model.cameraReadTimeZone)) (phone time). Google Photos opens in your browser.")
                    .font(.caption).fixedSize(horizontal: false, vertical: true)
                HStack {
                    if let email = app.preferences.googleAccountEmail, app.googleConnected {
                        Text("Connected as \(email)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if app.googleBusy {
                        ProgressView().controlSize(.small)
                        Button("Stop") { app.cancelGooglePick() }.controlSize(.small)
                    } else if app.googleConnected {
                        Button("Choose from Google Photos…") { pick(ref) }
                            .buttonStyle(.borderedProminent).controlSize(.small)
                    } else {
                        Button("Connect Google Photos…") { pick(ref) }.controlSize(.small)
                    }
                }
                status
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4])).foregroundStyle(.secondary.opacity(0.5)))
        }
    }

    @ViewBuilder private var status: some View {
        if let s = app.googleStatus { Text(s).font(.caption).foregroundStyle(.secondary) }
    }

    private var gIcon: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(AngularGradient(colors: [.red, .yellow, .green, .blue, .red], center: .center))
            .frame(width: 16, height: 16)
    }

    private func pick(_ ref: MediaItem) {
        app.chooseFromGooglePhotos(model: model, cameraItemID: ref.id)
    }
}
