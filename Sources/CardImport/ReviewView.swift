import SwiftUI
import CardImportCore

struct ReviewView: View {
    @Bindable var app: AppController
    @Bindable var model: ImportSessionModel
    @State private var nameError = false
    @State private var confirmDelete = false
    @State private var wantsExisting = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    modePicker
                    modeRow
                    summaryBox
                    if model.importItems.contains(where: { $0.kind == .photo }) { timeCard }
                    if model.items.isEmpty {
                        emptyState("No photos or videos found on this card.")
                    } else if !hasVisibleItems {
                        emptyState(emptyFilterMessage)
                    } else {
                        ForEach(model.dayGroups, id: \.day) { group in
                            DaySection(model: model, group: group)
                        }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
            Divider()
            footer
                .padding(.horizontal, 14).padding(.vertical, 12)
        }
        .onAppear { if model.eventName.isEmpty { nameFocused = true } }
        .alert(
            model.importItems.isEmpty
                ? "Delete imported files from the card after import?"
                : "Delete \(Fmt.plural(model.importItems.count, "file")) from the card after import?",
            isPresented: $confirmDelete
        ) {
            Button("Cancel", role: .cancel) {}
            Button("Delete after import", role: .destructive) { model.deleteAfterImport = true }
        } message: {
            Text("Files are deleted only after their copy is verified by checksum. This applies to this import only and can't be undone.")
        }
    }

    // MARK: Mode

    private var modePicker: some View {
        Picker("", selection: $model.mode) {
            Text("Since last import").tag(SelectionMode.sinceLastImport)
            Text("Smart cluster").tag(SelectionMode.smartCluster)
            Text("Date range").tag(SelectionMode.dateRange)
            Text("All").tag(SelectionMode.all)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private var lastImported: Date? { app.currentRecord?.lastImportedCaptureDate }

    private var modeNote: String {
        switch model.mode {
        case .sinceLastImport:
            if let last = lastImported { return "Everything shot after your last import from this card (\(Fmt.dateTime(last)))." }
            return "This card has never been imported, so this falls back to Smart cluster."
        case .smartCluster:
            return "Starts at the newest file and walks back until there's a gap longer than \(Int(model.gapHours)) h between shots."
        case .dateRange:
            return "Pick any capture-date range."
        case .all:
            return "Everything on the card. Files already imported are deselected."
        }
    }

    private var modeRow: some View {
        HStack(spacing: 8) {
            Text(modeNote).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer()
            if model.mode == .smartCluster || (model.mode == .sinceLastImport && lastImported == nil) {
                HStack(spacing: 6) {
                    Text("Gap")
                    Slider(value: Binding(get: { model.gapHours }, set: { model.gapHours = $0 }),
                           in: 6...168, step: 6) { editing in
                        if !editing { app.updatePreferences { $0.clusterGapHours = model.gapHours } }
                    }
                    .frame(width: 110)
                    Text("\(Int(model.gapHours)) h").monospacedDigit()
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            if model.mode == .dateRange {
                HStack(spacing: 6) {
                    DatePicker("", selection: rangeBinding(start: true), displayedComponents: .date).labelsHidden()
                    Text("–")
                    DatePicker("", selection: rangeBinding(start: false), displayedComponents: .date).labelsHidden()
                }
                .font(.caption)
            }
        }
    }

    private func rangeBinding(start: Bool) -> Binding<Date> {
        let cal = Calendar.current
        return Binding(
            get: { (start ? model.dateRange?.lowerBound : model.dateRange?.upperBound) ?? Date() },
            set: { picked in
                let current = model.dateRange ?? picked...picked
                var from = start ? cal.startOfDay(for: picked) : current.lowerBound
                var to = start ? current.upperBound : endOfDay(picked)
                if from > to { if start { to = endOfDay(picked) } else { from = cal.startOfDay(for: picked) } }
                model.dateRange = from...to
            })
    }

    private func endOfDay(_ d: Date) -> Date {
        let cal = Calendar.current
        return (cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: d)) ?? d).addingTimeInterval(-1)
    }

    // MARK: Summary

    private var summaryBox: some View {
        let s = model.summary
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(summaryTitle(s)).font(.system(size: 15, weight: .semibold))
                Text("\(Fmt.plural(s.photos, "photo")) · \(Fmt.plural(s.videos, "video")) · \(Fmt.bytes(s.bytes))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Picker("", selection: $model.filter) {
                Text("All").tag(MediaFilter.all)
                Text("Photos").tag(MediaFilter.photos)
                Text("Videos").tag(MediaFilter.videos)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 190)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.12)))
    }

    private func summaryTitle(_ s: SelectionSummary) -> String {
        guard let first = s.first, let last = s.last else { return "Nothing selected" }
        let range = s.dayCount > 1 ? "\(Fmt.monthDay(first)) – \(Fmt.monthDay(last))" : Fmt.monthDay(first)
        return "\(range) · \(Fmt.plural(s.dayCount, "day"))"
    }

    private var hasVisibleItems: Bool {
        switch model.filter {
        case .all: return !model.items.isEmpty
        case .photos: return model.items.contains { $0.kind == .photo }
        case .videos: return model.items.contains { $0.kind == .video }
        }
    }

    private var emptyFilterMessage: String {
        switch model.filter {
        case .photos: return "No photos on this card."
        case .videos: return "No videos on this card."
        case .all: return "No photos or videos found on this card."
        }
    }

    private func emptyState(_ message: String) -> some View {
        Text(message)
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
    }

    // MARK: Footer

    private var footer: some View {
        let _ = app.volumeGeneration
        let items = model.importItems
        let block = model.block
        let unavailable = destinationUnavailable
        return VStack(alignment: .leading, spacing: 10) {
            // Destination first: the existing-folder picker below lists folders in this destination.
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 3) {
                    Text("Destination").font(.system(size: 11.5, weight: .semibold))
                    Text("(remembered)").font(.system(size: 11.5))
                }.foregroundStyle(.secondary)
                destinationMenu
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            eventField
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(treeText(items: items))
                .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 9).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.05)))

            spaceRow(block: block)

            if let e = app.importError {
                Text(e).font(.caption).foregroundStyle(.red)
            }

            HStack {
                Toggle("Eject card when done", isOn: Binding(get: { model.ejectWhenDone }, set: { v in
                    model.ejectWhenDone = v
                    app.updatePreferences { $0.ejectWhenDone = v }
                }))
                Toggle(isOn: Binding(get: { model.deleteAfterImport }, set: { v in
                    if v { confirmDelete = true } else { model.deleteAfterImport = false }
                })) {
                    Text("Delete from card after import").foregroundStyle(model.deleteAfterImport ? Color.red : Color.primary)
                }
                Spacer()
                Button(action: attemptImport) {
                    Text(items.isEmpty ? "Import" : "Import \(items.count)")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(block == .nothingSelected || block == .noDestination || isSpaceBlock(block) || existingUnchosen || unavailable)
            }
            .font(.system(size: 12.5))
            .toggleStyle(.checkbox)
        }
    }

    private func isSpaceBlock(_ b: ImportBlock?) -> Bool {
        if case .insufficientSpace = b { return true } else { return false }
    }

    private var destinationUnavailable: Bool {
        let _ = app.volumeGeneration
        guard let dest = model.destination else { return false }
        var isDir: ObjCBool = false
        return !(FileManager.default.fileExists(atPath: dest.path, isDirectory: &isDir) && isDir.boolValue)
    }

    /// "Add to existing" is showing but no folder is chosen yet, so the import would silently become a new event.
    private var existingUnchosen: Bool { wantsExisting && model.target == .newEvent }

    private func attemptImport() {
        if existingUnchosen || destinationUnavailable { return }
        if model.block == .missingEventName {
            nameError = true
            nameFocused = true
            return
        }
        guard model.canImport else { return }
        app.startImport(model)
    }

    // MARK: Event field (rev 3)

    private var isExisting: Bool {
        if case .existing = model.target { return true }
        return wantsExisting
    }

    private var eventField: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("", selection: Binding(get: { isExisting }, set: { existing in
                if existing {
                    wantsExisting = true
                    nameError = false
                    if let first = model.suggestedExisting ?? model.existingFolders.first {
                        model.target = .existing(first.name)
                    }
                } else {
                    wantsExisting = false
                    model.target = .newEvent
                }
            })) {
                Text("New event").tag(false)
                Text("Add to existing").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)

            if isExisting {
                existingPicker
            } else {
                Text("Event name").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.secondary)
                TextField(nameError ? "Event name is required" : "e.g. Hokkaido Trip", text: $model.eventName)
                    .textFieldStyle(.roundedBorder)
                    .focused($nameFocused)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.red, lineWidth: nameError ? 2 : 0))
                    .onSubmit { attemptImport() }
                    .onChange(of: model.eventName) { _, v in
                        if !ImportPlanner.sanitize(v).isEmpty { nameError = false }
                    }
                if nameError {
                    Text("Enter an event name (letters or numbers required).")
                        .font(.caption).foregroundStyle(.red)
                }
                if let suggestion = model.suggestedExisting {
                    Button {
                        wantsExisting = true
                        nameError = false
                        model.target = .existing(suggestion.name)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus.rectangle.on.folder")
                            Text("Add to \(suggestion.name) (updated \(Fmt.ago(suggestion.modified)))").lineLimit(1)
                        }
                        .font(.system(size: 11.5))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                    .help("Import this card into the folder you used most recently")
                }
            }
        }
        .onChange(of: model.destination) { _, _ in wantsExisting = false }
    }

    @ViewBuilder private var existingPicker: some View {
        Text("Event folder").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.secondary)
        if model.existingFolders.isEmpty {
            Text("No event folders in \(model.destination?.lastPathComponent ?? "the destination") yet.")
                .font(.caption).foregroundStyle(.secondary)
                .padding(.vertical, 4)
        } else {
            Picker("", selection: Binding<String>(get: {
                if case let .existing(name) = model.target { return name }
                return ""
            }, set: { name in
                model.target = .existing(name)
            })) {
                if case .newEvent = model.target { Text("Choose a folder…").tag("") }
                ForEach(model.existingFolders, id: \.name) { folder in
                    Text("\(folder.name) · updated \(Fmt.ago(folder.modified))").tag(folder.name)
                }
            }
            .labelsHidden()
        }
    }

    private var destinationMenu: some View {
        let _ = app.volumeGeneration
        let dest = model.destination
        let unavailable = destinationUnavailable
        let free = unavailable ? nil : model.destinationAvailableBytes
        return Menu {
            if let dest {
                Button("✓ \(dest.lastPathComponent)") {}
                Divider()
            }
            Button("Choose folder…") {
                if let url = app.chooseFolder(startingAt: unavailable ? nil : model.destination) {
                    app.setDestination(url, for: model)
                }
                app.showPopover()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: unavailable ? "exclamationmark.triangle" : "folder")
                    .foregroundStyle(unavailable ? Color.orange : Color.primary)
                Text(dest?.lastPathComponent ?? "Choose a folder…")
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if unavailable {
                    Text("Unavailable")
                        .font(.caption)
                        .foregroundStyle(.red)
                } else if let free {
                    Text("\(Fmt.bytes(free)) free")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 9).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(unavailable ? Color.red.opacity(0.5) : Color.primary.opacity(0.15)))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
    }

    private func treeText(items: [MediaItem]) -> String {
        let folder = existingUnchosen ? "(choose an event folder)" : model.folderPreview
        return ImportPlanner.treePreview(destinationPath: model.destination?.path, folderName: folder, items: items)
    }

    @ViewBuilder private func spaceRow(block: ImportBlock?) -> some View {
        let _ = app.volumeGeneration
        let required = ImportPlanner.requiredBytes(model.importItems)
        let need = required + Int64((Double(required) * SpaceChecker.margin).rounded(.up))
        let free = model.destinationAvailableBytes
        let name = model.destination?.lastPathComponent ?? "destination"
        if block == .noDestination {
            Text("Choose a destination folder to continue.").font(.caption).foregroundStyle(.secondary)
        } else if destinationUnavailable {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                Text("Destination folder “\(name)” is unavailable. Reconnect the drive or choose another folder.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption).foregroundStyle(.red)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.1)))
        } else if let free {
            let ok = !isSpaceBlock(block)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(ok ? "✓ Enough space on \(name)" : "✕ Not enough space on \(name)")
                    Spacer()
                    Text("needs \(Fmt.bytes(need)) of \(Fmt.bytes(free)) free").foregroundStyle(.secondary)
                }
                .font(.caption)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.06))
                        Capsule().fill(ok ? Color.green : Color.red)
                            .frame(width: g.size.width * min(1, free > 0 ? Double(need) / Double(free) : 1))
                    }
                }
                .frame(height: 6)
            }
            if case let .insufficientSpace(short)? = block {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "xmark.octagon.fill")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Import blocked. You need \(Fmt.bytes(short)) more on \(name).").fontWeight(.semibold)
                        Text("Choose another destination or deselect some files. Nothing has been copied.")
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption).foregroundStyle(.red)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.1)))
            }
        }
    }

    // MARK: Time card

    private var timeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Adjust photo time").font(.system(size: 12.5, weight: .semibold))
                if model.photoOffset != 0 {
                    Text(TimeOffsetAdvisor.format(model.photoOffset)).foregroundStyle(Color.accentColor).fontWeight(.semibold)
                    if model.anchor != nil { Text("· anchored to phone photo").font(.caption).foregroundStyle(.secondary) }
                } else {
                    Text("off").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Adjust…") { app.showTimeSheet = true }.controlSize(.small)
            }
            if let sug = model.suggestedOffset, model.photoOffset == 0,
               let photo = firstOffsetPhoto, let cam = photo.cameraUTCOffsetSeconds {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                    Text("The camera clock is on UTC\(TimeOffsetAdvisor.format(TimeInterval(cam))), but photos were taken in \(Fmt.zoneLabel(model.targetTimeZone, at: photo.captureDate)).")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("Use \(TimeOffsetAdvisor.format(sug))") { model.setManualOffset(sug) }
                        .controlSize(.small)
                        .fixedSize()
                }
                .font(.caption)
                .padding(.horizontal, 9).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.orange.opacity(0.14)))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.1)))
    }

    private var firstOffsetPhoto: MediaItem? {
        model.importItems.first { $0.kind == .photo && $0.cameraUTCOffsetSeconds != nil }
    }
}

// MARK: Day section

struct DaySection: View {
    @Bindable var model: ImportSessionModel
    let group: DayGroup

    var body: some View {
        let visible = group.items.filter(matchesFilter)
        if !visible.isEmpty {
            let visibleSelected = visible.filter { model.selectedIDs.contains($0.id) }.count
            let allVisibleSelected = visibleSelected == visible.count
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(Fmt.dayHeader(group.day)).fontWeight(.semibold)
                    Text("\(visibleSelected)/\(visible.count) selected").foregroundStyle(.secondary)
                    Spacer()
                    Button(allVisibleSelected ? "Deselect day" : "Select day") {
                        toggleVisible(visible, allSelected: allVisibleSelected)
                    }
                    .buttonStyle(.link)
                }
                .font(.caption)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 4)], spacing: 4) {
                    ForEach(visible) { item in
                        ThumbCell(item: item, selected: model.selectedIDs.contains(item.id),
                                  imported: model.alreadyImported.contains(item.id))
                            .onTapGesture { model.toggle(item.id) }
                    }
                }
            }
            .opacity(visibleSelected == 0 ? 0.45 : 1)
        }
    }

    private func toggleVisible(_ visible: [MediaItem], allSelected: Bool) {
        if model.filter == .all {
            model.toggleDay(group.day)
            return
        }
        if allSelected {
            for item in visible where model.selectedIDs.contains(item.id) {
                model.toggle(item.id)
            }
        } else {
            for item in visible where !model.selectedIDs.contains(item.id) {
                model.toggle(item.id)
            }
        }
    }

    private func matchesFilter(_ item: MediaItem) -> Bool {
        switch model.filter {
        case .all: return true
        case .photos: return item.kind == .photo
        case .videos: return item.kind == .video
        }
    }
}

struct ThumbCell: View {
    let item: MediaItem
    let selected: Bool
    let imported: Bool
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.25))
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: item.kind == .video ? "film" : "photo").foregroundStyle(.secondary)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .saturation(selected ? 1 : 0.35)
        .brightness(selected ? 0 : -0.1)
        .overlay(alignment: .topTrailing) {
            ZStack {
                Circle().fill(selected ? Color.accentColor : Color.black.opacity(0.2))
                Circle().stroke(Color.white.opacity(0.9), lineWidth: 1.5)
                if selected { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white) }
            }
            .frame(width: 15, height: 15).padding(3)
        }
        .overlay(alignment: .topLeading) {
            if item.kind == .video {
                Text("▶ \(item.url.pathExtension.uppercased())")
                    .font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.55)))
                    .padding(3)
            }
        }
        .overlay(alignment: .bottom) {
            if imported {
                Text("Imported").font(.system(size: 8.5)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).background(Color.black.opacity(0.6))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(selected ? Color.accentColor : .clear, lineWidth: 2))
        .help("\(item.url.lastPathComponent) · \(Fmt.dateTime(item.captureDate))")
        .contentShape(Rectangle())
        .task(id: item.id) {
            switch item.kind {
            case .photo: image = await Thumbnails.shared.load(item.url, maxPixel: 160)
            case .video: image = await Thumbnails.shared.loadVideo(item, maxPixel: 160)
            }
        }
    }
}
