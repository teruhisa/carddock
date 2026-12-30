import SwiftUI
import CardImportCore

struct PanelView: View {
    @Bindable var app: AppController

    var body: some View {
        let size = app.preferredPopoverSize
        VStack(spacing: 0) {
            if showsStandardHeader {
                HeaderView(app: app)
                Divider()
            }
            content
        }
        .frame(width: size.width, height: size.height)
        .overlay {
            if app.showTimeSheet, case .review(let model) = app.phase {
                ModalBackdrop { TimeSheetView(app: app, model: model) }
            }
        }
        .background {
            Button("") { app.openSettings() }
                .keyboardShortcut(",", modifiers: .command)
                .hidden()
        }
    }

    /// Onboarding, IdleView (Compact Readiness Hub), and ReviewView (Split Studio) render their own tailored unified headers.
    private var showsStandardHeader: Bool {
        if app.needsOnboarding { return false }
        switch app.phase {
        case .idle, .review: return false
        case .scanning, .copying, .done: return true
        }
    }

    @ViewBuilder private var content: some View {
        if app.needsOnboarding {
            OnboardingView(app: app)
        } else {
            switch app.phase {
            case .idle:
                IdleView(app: app)
            case .scanning(let card):
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Reading \(card.name)…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .review(let model):
                ReviewView(app: app, model: model)
            case .copying(let state):
                CopyingView(app: app, state: state)
            case .done(let state):
                DoneView(app: app, state: state)
            }
        }
    }
}

struct ModalBackdrop<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ZStack {
            Color.black.opacity(0.28).ignoresSafeArea()
            ViewThatFits(in: .vertical) {
                content
                    .padding(18)
                    .frame(width: 520)
                ScrollView {
                    content
                        .padding(18)
                        .frame(width: 520)
                }
                .frame(width: 520, height: 536)
            }
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .windowBackgroundColor)))
            .shadow(color: .black.opacity(0.35), radius: 25, y: 10)
        }
    }
}

struct HeaderView: View {
    @Bindable var app: AppController

    var body: some View {
        HStack(spacing: 10) {
            if let card = app.currentCard {
                Text(card.brand == .generic ? "CARD" : Fmt.brand(card.brand).uppercased())
                    .font(.system(size: 11, weight: .bold))
                    .kerning(0.5)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary))
                    .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                VStack(alignment: .leading, spacing: 1) {
                    Text(card.name).fontWeight(.semibold)
                    Text(subtitle(card)).font(.caption).foregroundStyle(.secondary)
                }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text("CardDock").fontWeight(.semibold)
                    Text("Waiting for a camera card…")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button { app.openSettings() } label: { Image(systemName: "gearshape") }
                .buttonStyle(.borderless).help("Settings (⌘,)")
            if app.currentCard != nil, !isCopying {
                Button { app.ejectCurrentCard() } label: { Image(systemName: "eject") }
                    .buttonStyle(.borderless).help("Eject card")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private var isCopying: Bool { if case .copying = app.phase { return true } else { return false } }

    private func subtitle(_ card: MountedCard) -> String {
        var parts: [String] = []
        if case .review(let m) = app.phase { parts.append(Fmt.plural(m.items.count, "file")) }
        if let last = app.currentRecord?.lastImportAt {
            parts.append("last import \(Fmt.monthDay(last))")
        } else {
            parts.append("first import")
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: Compact Readiness Hub (Initial / Idle State — Candidate A)

struct IdleView: View {
    @Bindable var app: AppController

    var body: some View {
        let _ = app.volumeGeneration
        let dest = destinationInfo
        let recents = app.idleRecentFolders
        let hasError = app.scanError != nil

        VStack(spacing: 0) {
            // Compact Hub Header
            HStack(spacing: 8) {
                Circle()
                    .fill(hasError ? Color.red : (dest.unavailable ? Color.orange : Color.green))
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text("CardDock").font(.system(size: 13, weight: .semibold))
                    Text(hasError ? "Card read failed" : "Watching for camera cards")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button(hasError ? "Retry" : "Scan") { app.scanMountedVolumes() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button { app.openSettings() } label: { Image(systemName: "gearshape") }
                    .buttonStyle(.borderless)
                    .help("Settings (⌘,)")
            }
            .padding(.horizontal, 13).padding(.vertical, 10)

            Divider()

            // Main Hub Body
            VStack(alignment: .leading, spacing: 10) {
                if let release = app.bannerAvailableRelease {
                    updateBanner(release)
                }
                if let e = app.scanError {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(e)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Allow Removable Volumes in System Settings → Privacy & Security, then tap Retry.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.1)))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.red.opacity(0.3)))
                } else {
                    brandRow
                }

                destinationCard(dest)

                if !recents.isEmpty, let destURL = dest.url, !dest.unavailable {
                    recentSection(recents, root: destURL)
                }
            }
            .padding(.horizontal, 13).padding(.vertical, 11)

            Spacer(minLength: 0)

            Divider()

            // Subtle Footer Bar
            HStack(spacing: 10) {
                Text(app.preferences.autoOpenPanel ? "Insert an SD card to begin" : "Auto-open is off")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button("Settings…") { app.openSettings() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("·").font(.system(size: 11)).foregroundStyle(.tertiary)
                Button("Quit") { app.quit() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 13).padding(.vertical, 8)
            .background(Color.primary.opacity(0.03))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var enabledBrands: [CameraBrand] {
        CameraBrand.allCases.filter { app.preferences.enabledBrands.contains($0) }
    }

    private func updateBanner(_ release: ReleaseInfo) -> some View {
        let downloading: Bool = {
            if case .downloading = app.updateState { return true }
            return false
        }()
        return HStack(spacing: 8) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 1) {
                Text("CardDock \(release.tagName) available")
                    .font(.system(size: 11.5, weight: .semibold))
                Text(downloading ? "Downloading & verifying DMG…" : "New release ready to install")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if downloading {
                ProgressView().controlSize(.small)
            } else {
                Button("Update") { app.downloadAndOpenUpdate(release) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                Button {
                    app.skipUpdate(release)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Dismiss this version")
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor.opacity(0.32)))
    }

    private var brandRow: some View {
        Button {
            app.openSettings(tab: .cameras)
        } label: {
            HStack(spacing: 5) {
                Text("Detecting:")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                if enabledBrands.isEmpty {
                    Text("None")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.orange)
                } else {
                    ForEach(enabledBrands.prefix(4), id: \.self) { brand in
                        Text(brand == .generic ? "DCIM" : Fmt.brand(brand))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.07)))
                    }
                    if enabledBrands.count > 4 {
                        Text("+\(enabledBrands.count - 4)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 4)
                Text(app.preferences.autoOpenPanel ? "Auto-open" : "Manual")
                    .font(.system(size: 10.5)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Click to edit detected camera brands in Settings")
    }

    private struct DestInfo {
        let url: URL?
        let unavailable: Bool
        let freeBytes: Int64?
    }

    private var destinationInfo: DestInfo {
        guard let path = app.preferences.destinationPath else {
            return DestInfo(url: nil, unavailable: false, freeBytes: nil)
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
        let free = exists ? (try? SpaceChecker.availableBytes(at: url)) : nil
        return DestInfo(url: url, unavailable: !exists, freeBytes: free)
    }

    private func destinationCard(_ info: DestInfo) -> some View {
        HStack(spacing: 8) {
            Image(systemName: info.unavailable ? "exclamationmark.triangle.fill" : "folder.fill")
                .font(.system(size: 14))
                .foregroundStyle(info.unavailable ? Color.orange : Color.accentColor)
            VStack(alignment: .leading, spacing: 1) {
                Text(info.url?.lastPathComponent ?? "No destination set")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let _ = info.url {
                    if info.unavailable {
                        Text("Drive disconnected")
                            .font(.system(size: 10.5)).foregroundStyle(.red)
                    } else if let free = info.freeBytes {
                        Text("\(Fmt.bytes(free)) free · Destination")
                            .font(.system(size: 10.5)).foregroundStyle(.secondary)
                    } else {
                        Text("Destination")
                            .font(.system(size: 10.5)).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Choose where event folders go")
                        .font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            if let url = info.url, !info.unavailable {
                Button("Open ↗") { app.showInFinder(url) }
                    .controlSize(.small)
            } else {
                Button(info.url == nil ? "Choose…" : "Change…") { app.chooseDefaultDestination() }
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(info.unavailable ? Color.red.opacity(0.45) : Color.primary.opacity(0.1)))
    }

    private func recentSection(_ folders: [EventFolder], root: URL) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("RECENT EVENT FOLDERS")
                .font(.system(size: 10, weight: .bold))
                .kerning(0.4)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 2)
                .padding(.bottom, 1)
            ForEach(folders, id: \.name) { folder in
                Button {
                    app.showInFinder(root.appendingPathComponent(folder.name, isDirectory: true))
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "folder")
                            .font(.system(size: 11.5)).foregroundStyle(.secondary)
                        Text(folder.name)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text(Fmt.ago(folder.modified))
                            .font(.system(size: 10.5)).foregroundStyle(.tertiary)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 6).padding(.vertical, 5)
                    .contentShape(Rectangle())
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: Copying

struct CopyingView: View {
    @Bindable var app: AppController
    let state: CopyState
    @State private var confirmCancel = false

    var body: some View {
        let p = state.progress
        let done = p.filesDone >= p.filesTotal
        VStack(alignment: .leading, spacing: 11) {
            Text("Importing to “\(state.folderName)”").font(.system(size: 14, weight: .semibold))
            ProgressView(value: p.fraction)
            TimelineView(.periodic(from: state.startedAt, by: 1.0)) { context in
                let elapsed = max(0, context.date.timeIntervalSince(state.startedAt))
                let remaining = ProgressFormatter.remaining(bytesDone: p.bytesDone, bytesTotal: p.bytesTotal, elapsed: elapsed)
                HStack {
                    Text("\(p.filesDone) of \(Fmt.plural(p.filesTotal, "file"))")
                    Spacer()
                    Text("\(Fmt.bytes(p.bytesDone)) of \(Fmt.bytes(p.bytesTotal))")
                    Spacer()
                    Text(statusText(done: done, elapsed: elapsed, remaining: remaining))
                }
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }

            VStack(alignment: .leading, spacing: 5) {
                step("Checked free space", .done)
                step("Created folders", .done)
                step(state.backupDestinationName.map { "Copying and verifying \(Fmt.plural(p.filesTotal, "file")) (+ backup to \($0))" }
                     ?? "Copying and verifying \(Fmt.plural(p.filesTotal, "file"))",
                     done ? .done : .active)
                if let t = state.writesTime {
                    step(state.shiftsVideos ? "Writing corrected photo & video times (\(t))" : "Writing corrected photo times (\(t))",
                         done ? .done : .active)
                }
                if state.deletes { step("Deleting verified files from card", done ? .active : .pending) }
                if state.ejects { step("Ejecting card", .pending) }
            }
            .font(.system(size: 12.5))

            Spacer(minLength: 0)

            HStack {
                Text(state.cancelling
                     ? "Cancelling after the current file finishes…"
                     : "Progress also shows on the menu bar icon.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(state.cancelling ? "Cancelling…" : "Cancel") { confirmCancel = true }
                    .disabled(state.cancelling || done)
            }
        }
        .padding(16)
        .alert("Cancel import?", isPresented: $confirmCancel) {
            Button("Keep importing", role: .cancel) {}
            Button("Cancel import") { app.cancelImport() }
        } message: {
            Text("Files copied so far stay in the event folder. Nothing on the card is deleted.")
        }
    }

    private func statusText(done: Bool, elapsed: TimeInterval, remaining: TimeInterval?) -> String {
        if state.cancelling { return "cancelling…" }
        if done { return "finishing…" }
        if let remaining { return "about \(Fmt.duration(remaining)) left" }
        if elapsed >= 2 { return "copying… (\(Fmt.duration(elapsed)))" }
        return "estimating…"
    }

    enum StepState { case done, active, pending }

    private func step(_ label: String, _ s: StepState) -> some View {
        HStack(spacing: 8) {
            Circle().frame(width: 8, height: 8).opacity(0.7)
            Text((s == .done ? "✓ " : "") + label)
        }
        .foregroundStyle(s == .done ? Color.green : s == .active ? Color.primary : Color.secondary)
        .fontWeight(s == .active ? .semibold : .regular)
    }
}

// MARK: Done

struct DoneView: View {
    @Bindable var app: AppController
    let state: DoneState

    var body: some View {
        let r = state.result
        let ok = !r.cancelled && r.failed.isEmpty
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 9) {
                    ZStack {
                        Circle().fill((ok ? Color.green : Color.orange).opacity(0.15)).frame(width: 42, height: 42)
                        Image(systemName: ok ? "checkmark" : "exclamationmark").font(.system(size: 20, weight: .bold))
                            .foregroundStyle(ok ? Color.green : Color.orange)
                    }
                    Text(r.cancelled ? "Import cancelled" : ok ? "Import complete" : "Import finished with problems")
                        .font(.system(size: 15, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    let summary = "\(Fmt.plural(r.importedItemIDs.count, "file")) · \(Fmt.plural(r.photoCount, "photo")), \(Fmt.plural(r.videoCount, "video"))"
                    Text(r.importedItemIDs.isEmpty ? summary : "\(summary) · verified")
                        .font(.callout).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(r.eventFolder.path)
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    if let backup = r.secondaryEventFolder {
                        Text("Backup: \(backup.path)")
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                    if !r.failed.isEmpty {
                        Text("\(Fmt.plural(r.failed.count, "file")) failed verification and \(r.failed.count == 1 ? "stays" : "stay") on the card:\n" +
                             r.failed.prefix(5).map(\.lastPathComponent).joined(separator: ", "))
                            .font(.caption).foregroundStyle(.red).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !r.timeShiftFailures.isEmpty {
                        Text("Timestamp could not be written to \(Fmt.plural(r.timeShiftFailures.count, "file")).")
                            .font(.caption).foregroundStyle(.orange).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !r.deletedFromCard.isEmpty {
                        Text("Deleted \(Fmt.plural(r.deletedFromCard.count, "verified file")) from the card.")
                            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if state.ejected {
                        Text("Card ejected. You can remove it now.")
                            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let e = app.importError {
                        Text(e)
                            .font(.caption).foregroundStyle(.red).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            HStack(spacing: 8) {
                Button("Show in Finder") { app.showInFinder(r.eventFolder) }
                if let backup = r.secondaryEventFolder {
                    Button("Show Backup") { app.showInFinder(backup) }
                }
                Spacer(minLength: 0)
                Button("Done") { app.dismissDone() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.03))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
