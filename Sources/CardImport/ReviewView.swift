import SwiftUI
import CardImportCore

/// Split Studio Layout (680 × 580 — Candidate A):
/// Unified top bar + scrollable left Media Canvas + dedicated right Action Inspector sidebar.
struct ReviewView: View {
    @Bindable var app: AppController
    @Bindable var model: ImportSessionModel
    @State private var nameError = false
    @State private var confirmDelete = false
    @State private var wantsExisting = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            unifiedTopBar
            Divider()
            HStack(spacing: 0) {
                mediaCanvas
                Divider()
                actionSidebar
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { if model.eventName.isEmpty { nameFocused = true } }
        .alert(model.importItems.isEmpty
               ? "Delete imported files from the card after import?"
               : "Delete \(Fmt.plural(model.importItems.count, "file")) from the card after import?",
               isPresented: $confirmDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete after import", role: .destructive) { model.deleteAfterImport = true }
        } message: {
            Text("Files are deleted only after their copy is verified by checksum. This applies to this import only and can't be undone.")
        }
    }

    // MARK: Unified Top Bar

    private var unifiedTopBar: some View {
        let card = model.card
        return HStack(spacing: 10) {
            Text(card.brand == .generic ? "CARD" : Fmt.brand(card.brand).uppercased())
                .font(.system(size: 10.5, weight: .bold))
                .kerning(0.5)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary))
                .foregroundStyle(Color(nsColor: .windowBackgroundColor))

            VStack(alignment: .leading, spacing: 1) {
                Text(card.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(cardSubtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .layoutPriority(1)

            Spacer(minLength: 6)

            Picker("", selection: $model.mode) {
                Text("Since last").tag(SelectionMode.sinceLastImport)
                Text("Smart cluster").tag(SelectionMode.smartCluster)
                Text("Dates").tag(SelectionMode.dateRange)
                Text("All").tag(SelectionMode.all)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 310)

            HStack(spacing: 8) {
                Button { app.openSettings() } label: { Image(systemName: "gearshape") }
                    .buttonStyle(.borderless).help("Settings (⌘,)")
                Button { app.ejectCurrentCard() } label: { Image(systemName: "eject") }
                    .buttonStyle(.borderless).help("Eject card")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private var cardSubtitle: String {
        var parts = [Fmt.plural(model.items.count, "file")]
        if let last = app.currentRecord?.lastImportAt {
            parts.append("last \(Fmt.monthDay(last))")
        } else {
            parts.append("first import")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Left Media Canvas

    private var mediaCanvas: some View {
        VStack(spacing: 0) {
            // Summary & Filter Strip
            VStack(alignment: .leading, spacing: 7) {
                let s = model.summary
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(summaryTitle(s))
                            .font(.system(size: 14, weight: .bold))
                            .lineLimit(1)
                        Text("\(Fmt.plural(s.photos, "photo")) · \(Fmt.plural(s.videos, "video")) · \(Fmt.bytes(s.bytes))")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Picker("", selection: $model.filter) {
                        Text("All").tag(MediaFilter.all)
                        Text("Photos").tag(MediaFilter.photos)
                        Text("Videos").tag(MediaFilter.videos)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 162)
                }

                modeControlRow
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(Color.accentColor.opacity(0.07))

            Divider()

            // Generous Scrollable Thumbnail Grid
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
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
                .padding(.horizontal, 12).padding(.vertical, 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var lastImported: Date? { app.currentRecord?.lastImportedCaptureDate }

    private var modeNote: String {
        switch model.mode {
        case .sinceLastImport:
            if let last = lastImported { return "Shot after \(Fmt.dateTime(last))" }
            return "First import — using Smart cluster"
        case .smartCluster:
            return "Walks back until a >\(Int(model.gapHours)) h gap"
        case .dateRange:
            return "Capture dates"
        case .all:
            return "All files (duplicates deselected)"
        }
    }

    private var modeControlRow: some View {
        HStack(spacing: 8) {
            Text(modeNote)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            if model.mode == .smartCluster || (model.mode == .sinceLastImport && lastImported == nil) {
                HStack(spacing: 5) {
                    Text("Gap")
                    Slider(value: Binding(get: { model.gapHours }, set: { model.gapHours = $0 }),
                           in: 6...168, step: 6) { editing in
                        if !editing { app.updatePreferences { $0.clusterGapHours = model.gapHours } }
                    }
                    .controlSize(.small)
                    .frame(width: 88)
                    Text("\(Int(model.gapHours)) h").monospacedDigit().fontWeight(.medium)
                }
                .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if model.mode == .dateRange {
                HStack(spacing: 4) {
                    DatePicker("", selection: rangeBinding(start: true), displayedComponents: .date)
                        .labelsHidden().controlSize(.small)
                    Text("–").foregroundStyle(.secondary)
                    DatePicker("", selection: rangeBinding(start: false), displayedComponents: .date)
                        .labelsHidden().controlSize(.small)
                }
                .font(.system(size: 11))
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
            .padding(.vertical, 60)
    }

    // MARK: Right Action Inspector Sidebar (276 pt)

    private var actionSidebar: some View {
        let _ = app.volumeGeneration
        let items = model.importItems
        let block = model.block
        let unavailable = destinationUnavailable
        let backupBad = backupDestinationUnavailable

        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    destinationSection(block: block, unavailable: unavailable, backupUnavailable: backupBad, items: items)
                    eventSection(items: items)
                    if !items.isEmpty { photoTimeSection }
                    if let e = app.importError {
                        Text(e)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 13).padding(.vertical, 12)
            }

            Divider()

            // Pinned Bottom Action Dock
            VStack(alignment: .leading, spacing: 9) {
                VStack(alignment: .leading, spacing: 5) {
                    Toggle("Eject card when done", isOn: Binding(get: { model.ejectWhenDone }, set: { v in
                        model.ejectWhenDone = v
                        app.updatePreferences { $0.ejectWhenDone = v }
                    }))
                    Toggle(isOn: Binding(get: { model.deleteAfterImport }, set: { v in
                        if v { confirmDelete = true } else { model.deleteAfterImport = false }
                    })) {
                        Text("Delete from card after import")
                            .foregroundStyle(model.deleteAfterImport ? Color.red : Color.primary)
                    }
                }
                .font(.system(size: 12))
                .toggleStyle(.checkbox)

                Button(action: attemptImport) {
                    Text(importButtonTitle(items: items, block: block, unavailable: unavailable || backupBad))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(block == .nothingSelected || block == .noDestination || isSpaceBlock(block) || existingUnchosen || unavailable || backupBad)
            }
            .padding(.horizontal, 13).padding(.vertical, 11)
        }
        .frame(width: 276)
        .frame(maxHeight: .infinity)
        .background(Color.primary.opacity(0.025))
    }

    private func importButtonTitle(items: [MediaItem], block: ImportBlock?, unavailable: Bool) -> String {
        if unavailable { return "Destination Unavailable" }
        if isSpaceBlock(block) { return "Insufficient Space" }
        if items.isEmpty { return "Import" }
        return "Import \(Fmt.plural(items.count, "File"))"
    }

    // MARK: Sidebar 1 — Destination + Embedded Space Bar

    private func destinationSection(block: ImportBlock?, unavailable: Bool, backupUnavailable: Bool, items: [MediaItem]) -> some View {
        let dest = model.destination
        let free = unavailable ? nil : model.destinationAvailableBytes
        let required = ImportPlanner.requiredBytes(items)
        let need = required + Int64((Double(required) * SpaceChecker.margin).rounded(.up))
        let spaceBad = if case .insufficientSpace = block { true } else { false }
        let backupSpaceBad = if case .insufficientBackupSpace = block { true } else { false }
        let name = dest?.lastPathComponent ?? "destination"
        let sec = model.activeSecondaryDestination
        let secFree = backupUnavailable ? nil : model.secondaryDestinationAvailableBytes

        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                sectionLabel("Destination")
                Spacer()
                Text("remembered").font(.system(size: 10.5)).foregroundStyle(.tertiary)
            }

            Menu {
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
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: unavailable ? "exclamationmark.triangle.fill" : "folder.fill")
                            .font(.system(size: 12.5))
                            .foregroundStyle(unavailable ? Color.orange : Color.accentColor)
                        Text(dest?.lastPathComponent ?? "Choose a folder…")
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 4)
                        if unavailable {
                            Text("Unavailable")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.red)
                        } else if let free {
                            Text("\(Fmt.bytes(free)) free")
                                .font(.system(size: 11))
                                .foregroundStyle(spaceBad ? Color.red : Color.secondary)
                        }
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }

                    if let free, !unavailable {
                        GeometryReader { g in
                            let ratio = free > 0 ? min(1, Double(need) / Double(free)) : 1
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.08))
                                Capsule().fill(spaceBad ? Color.red : Color.green)
                                    .frame(width: max(ratio > 0 ? 4 : 0, g.size.width * ratio))
                            }
                        }
                        .frame(height: 4)
                    }
                }
                .padding(.horizontal, 9).padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke((unavailable || spaceBad) ? Color.red.opacity(0.55) : Color.primary.opacity(0.14)))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)

            // Optional Simultaneous Backup Drive
            if let sec {
                HStack(spacing: 6) {
                    Image(systemName: backupUnavailable ? "exclamationmark.triangle.fill" : "externaldrive.badge.checkmark")
                        .font(.system(size: 11))
                        .foregroundStyle((backupUnavailable || backupSpaceBad) ? Color.red : Color.green)
                    Text("Backup: \(sec.lastPathComponent)")
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    if backupUnavailable {
                        Text("Offline").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.red)
                    } else if let secFree {
                        Text("\(Fmt.bytes(secFree))").font(.system(size: 10.5)).foregroundStyle(backupSpaceBad ? Color.red : Color.secondary)
                    }
                    Button {
                        app.setSecondaryDestination(nil, for: model)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Remove backup drive")
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.045)))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke((backupUnavailable || backupSpaceBad) ? Color.red.opacity(0.45) : Color.primary.opacity(0.08)))
            } else {
                Button {
                    if let url = app.chooseFolder(startingAt: nil) {
                        app.setSecondaryDestination(url, for: model)
                    }
                    app.showPopover()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus.circle")
                        Text("Add simultaneous backup drive…")
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .padding(.top, 1)
            }

            if block == .noDestination {
                Text("Choose a destination folder to continue.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            } else if unavailable {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text("“\(name)” is unavailable. Reconnect the drive or choose another folder.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 11)).foregroundStyle(.red)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.red.opacity(0.1)))
            } else if backupUnavailable, let sec {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text("Backup drive “\(sec.lastPathComponent)” is disconnected. Reconnect it or remove backup.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 11)).foregroundStyle(.red)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.red.opacity(0.1)))
            } else if case let .insufficientSpace(short)? = block {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "xmark.octagon.fill")
                    Text("Need \(Fmt.bytes(short)) more on \(name). Choose another drive or deselect files.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 11)).foregroundStyle(.red)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.red.opacity(0.1)))
            } else if case let .insufficientBackupSpace(short)? = block, let sec {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "xmark.octagon.fill")
                    Text("Need \(Fmt.bytes(short)) more on backup “\(sec.lastPathComponent)”.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 11)).foregroundStyle(.red)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.red.opacity(0.1)))
            }
        }
    }

    // MARK: Sidebar 2 — Event (New / Existing + Recent Chip + Path Pill)

    private var isExisting: Bool {
        if case .existing = model.target { return true }
        return wantsExisting
    }

    private func eventSection(items: [MediaItem]) -> some View {
        let folder = existingUnchosen ? "(choose an event folder)" : model.folderPreview
        let fullTree = ImportPlanner.treePreview(destinationPath: model.destination?.path, folderName: folder,
                                                 items: items, layout: model.folderLayout)
        let photoItems = items.filter { $0.kind == .photo }
        let videoCount = items.count - photoItems.count
        let sidecarCount = items.reduce(0) { $0 + $1.sidecars.count }

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                sectionLabel("Event")
                Spacer()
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
                    Text("New").tag(false)
                    Text("Existing").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.mini)
                .frame(width: 116)
            }

            if isExisting {
                if model.existingFolders.isEmpty {
                    Text("No event folders in \(model.destination?.lastPathComponent ?? "the destination") yet.")
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                        .padding(.vertical, 3)
                } else {
                    Picker("", selection: Binding<String>(get: {
                        if case let .existing(name) = model.target { return name }
                        return ""
                    }, set: { name in
                        model.target = .existing(name)
                    })) {
                        if case .newEvent = model.target { Text("Choose a folder…").tag("") }
                        ForEach(model.existingFolders, id: \.name) { f in
                            Text("\(f.name) · \(Fmt.ago(f.modified))").tag(f.name)
                        }
                    }
                    .labelsHidden()
                }
            } else {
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
                        .font(.system(size: 11)).foregroundStyle(.red)
                }
                if let suggestion = model.suggestedExisting {
                    Button {
                        wantsExisting = true
                        nameError = false
                        model.target = .existing(suggestion.name)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus.rectangle.on.folder")
                            Text("Add to \(suggestion.name) (\(Fmt.ago(suggestion.modified)))")
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                    .help("Import this card into the folder you used most recently")
                }
            }

            // Compact Live Path Preview Pill (hover for full folder tree)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "folder")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                    Text(folder + "/")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Text(compactSubfolderLine(photoItems: photoItems, videos: videoCount, sidecars: sidecarCount))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.05)))
            .help(fullTree)
        }
        .onChange(of: model.destination) { _, _ in wantsExisting = false }
    }

    private func compactSubfolderLine(photoItems: [MediaItem], videos: Int, sidecars: Int) -> String {
        if photoItems.isEmpty && videos == 0 { return "No files selected" }
        var parts: [String] = []
        if model.folderLayout == .splitRawJpg {
            let raw = photoItems.filter { MediaClassifier.isRAWExtension($0.url.pathExtension) }.count
            let jpg = photoItems.count - raw
            if raw > 0 { parts.append("RAW (\(raw))") }
            if jpg > 0 { parts.append("JPG (\(jpg))") }
        } else if !photoItems.isEmpty {
            parts.append("Photos (\(photoItems.count))")
        }
        if videos > 0 { parts.append("Videos (\(videos))") }
        if sidecars > 0 { parts.append("+\(sidecars) sidecar\(sidecars == 1 ? "" : "s")") }
        return parts.joined(separator: " · ")
    }

    // MARK: Sidebar 3 — Camera Clock

    private var photoTimeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                sectionLabel("Camera Clock")
                Spacer()
                Button(model.photoOffset != 0 ? "\(TimeOffsetAdvisor.format(model.photoOffset)) · Edit…" : "Adjust…") {
                    app.showTimeSheet = true
                }
                .controlSize(.small)
            }

            if let sug = model.suggestedOffset, model.photoOffset == 0,
               let photo = firstOffsetPhoto, let cam = photo.cameraUTCOffsetSeconds {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("Camera UTC\(TimeOffsetAdvisor.format(TimeInterval(cam))) vs \(Fmt.zoneLabel(model.targetTimeZone, at: photo.captureDate)).")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 11))
                    Button("Apply \(TimeOffsetAdvisor.format(sug))") { model.setManualOffset(sug) }
                        .controlSize(.small)
                        .frame(maxWidth: .infinity)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.14)))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.orange.opacity(0.32)))
            } else if model.photoOffset != 0 {
                let hasPhotos = model.importItems.contains { $0.kind == .photo }
                let hasVideos = model.importItems.contains { $0.kind == .video }
                let offset = TimeOffsetAdvisor.format(model.photoOffset)
                let anchored = model.anchor != nil ? " (anchored)" : ""
                if hasPhotos && hasVideos && model.shiftVideoTimestamps {
                    activeOffsetRow("Shifting photos & videos by \(offset)\(anchored)")
                } else if hasPhotos {
                    activeOffsetRow("Shifting photos by \(offset)\(anchored)")
                } else if hasVideos && model.shiftVideoTimestamps {
                    activeOffsetRow("Shifting videos by \(offset)\(anchored)")
                } else {
                    HStack(alignment: .top, spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text("Offset set, but video shifting is off")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            } else {
                Text("No time shift (camera clock kept)")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }

    private func activeOffsetRow(_ message: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
            Text(message)
                .lineLimit(1).truncationMode(.tail)
        }
        .font(.system(size: 11)).foregroundStyle(.secondary)
    }

    private var firstOffsetPhoto: MediaItem? {
        model.importItems.first { $0.kind == .photo && $0.cameraUTCOffsetSeconds != nil }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10.5, weight: .bold))
            .kerning(0.4)
            .foregroundStyle(.secondary)
    }

    // MARK: Validation Helpers

    private func isSpaceBlock(_ b: ImportBlock?) -> Bool {
        switch b {
        case .insufficientSpace?, .insufficientBackupSpace?: return true
        default: return false
        }
    }

    private var destinationUnavailable: Bool {
        let _ = app.volumeGeneration
        guard let dest = model.destination else { return false }
        var isDir: ObjCBool = false
        return !(FileManager.default.fileExists(atPath: dest.path, isDirectory: &isDir) && isDir.boolValue)
    }

    private var backupDestinationUnavailable: Bool {
        let _ = app.volumeGeneration
        guard let sec = model.activeSecondaryDestination else { return false }
        var isDir: ObjCBool = false
        return !(FileManager.default.fileExists(atPath: sec.path, isDirectory: &isDir) && isDir.boolValue)
    }

    /// "Add to existing" is showing but no folder is chosen yet, so the import would silently become a new event.
    private var existingUnchosen: Bool { wantsExisting && model.target == .newEvent }

    private func attemptImport() {
        if existingUnchosen || destinationUnavailable || backupDestinationUnavailable { return }
        if model.block == .missingEventName {
            nameError = true
            nameFocused = true
            return
        }
        guard model.canImport else { return }
        app.startImport(model)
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
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 5)], spacing: 5) {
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
