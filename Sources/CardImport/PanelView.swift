import SwiftUI
import CardImportCore

struct PanelView: View {
    @Bindable var app: AppController

    var body: some View {
        VStack(spacing: 0) {
            HeaderView(app: app)
            Divider()
            content
        }
        .frame(width: 560, height: 740)
        .overlay {
            if app.showTimeSheet, case .review(let model) = app.phase {
                ModalBackdrop { TimeSheetView(app: app, model: model) }
            }
        }
    }

    @ViewBuilder private var content: some View {
        if app.showingSettings {
            SettingsView(app: app)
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
            Color.black.opacity(0.25).ignoresSafeArea()
            content
                .padding(18)
                .frame(width: 520)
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
                    Text("Card Import").fontWeight(.semibold)
                    Text("Waiting for a camera card…").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button { app.showingSettings.toggle() } label: { Image(systemName: "gearshape") }
                .buttonStyle(.borderless).help("Settings")
            if app.currentCard != nil, !isCopying {
                Button { app.ejectCurrentCard() } label: { Image(systemName: "eject") }
                    .buttonStyle(.borderless).help("Eject card")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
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

struct IdleView: View {
    @Bindable var app: AppController
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let e = app.scanError {
                Text(e)
                    .foregroundStyle(.red)
                    .font(.callout)
                Text("If macOS blocked access to the card, allow Removable Volumes in System Settings → Privacy & Security, then retry.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Retry scan") {
                    app.scanMountedVolumes()
                }
                .buttonStyle(.bordered)
                .padding(.top, 4)
            } else {
                Text("No card mounted. Insert an SD card and this panel opens automatically.")
                    .foregroundStyle(.secondary)
                Button("Scan for cards") {
                    app.scanMountedVolumes()
                }
                .buttonStyle(.bordered)
                .padding(.top, 4)
            }
            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
        VStack(alignment: .leading, spacing: 12) {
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

            VStack(alignment: .leading, spacing: 6) {
                step("Checked free space", .done)
                step("Created folders", .done)
                step("Copying and verifying \(Fmt.plural(p.filesTotal, "file"))", done ? .done : .active)
                if let t = state.writesTime { step("Writing corrected photo times (\(t))", done ? .done : .active) }
                if state.deletes { step("Deleting verified files from card", done ? .active : .pending) }
                if state.ejects { step("Ejecting card", .pending) }
            }
            .font(.system(size: 12.5))

            HStack {
                Text(state.cancelling
                     ? "Cancelling after the current file finishes…"
                     : "You can close this panel. Progress also shows on the menu bar icon.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(state.cancelling ? "Cancelling…" : "Cancel") { confirmCancel = true }
                    .disabled(state.cancelling || done)
            }
            Spacer()
        }
        .padding(18)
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
        if let rem = remaining { return "about \(Fmt.duration(rem)) left" }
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
        VStack(spacing: 10) {
            Spacer()
            ZStack {
                Circle().fill((ok ? Color.green : Color.orange).opacity(0.15)).frame(width: 44, height: 44)
                Image(systemName: ok ? "checkmark" : "exclamationmark").font(.system(size: 22, weight: .bold))
                    .foregroundStyle(ok ? Color.green : Color.orange)
            }
            Text(r.cancelled ? "Import cancelled" : ok ? "Import complete" : "Import finished with problems")
                .font(.system(size: 15, weight: .semibold))
            let summary = "\(Fmt.plural(r.importedItemIDs.count, "file")) · \(Fmt.plural(r.photoCount, "photo")), \(Fmt.plural(r.videoCount, "video"))"
            Text(r.importedItemIDs.isEmpty ? summary : "\(summary) · verified")
                .font(.callout).foregroundStyle(.secondary)
            Text(r.eventFolder.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            if !r.failed.isEmpty {
                Text("\(Fmt.plural(r.failed.count, "file")) failed verification and \(r.failed.count == 1 ? "stays" : "stay") on the card:\n" +
                     r.failed.prefix(5).map(\.lastPathComponent).joined(separator: ", "))
                    .font(.caption).foregroundStyle(.red).multilineTextAlignment(.center)
            }
            if !r.timeShiftFailures.isEmpty {
                Text("Photo time could not be written to \(Fmt.plural(r.timeShiftFailures.count, "file")).")
                    .font(.caption).foregroundStyle(.orange)
            }
            if !r.deletedFromCard.isEmpty {
                Text("Deleted \(Fmt.plural(r.deletedFromCard.count, "verified file")) from the card.").font(.caption).foregroundStyle(.secondary)
            }
            if state.ejected { Text("Card ejected. You can remove it now.").font(.caption).foregroundStyle(.secondary) }
            if let e = app.importError { Text(e).font(.caption).foregroundStyle(.red) }
            HStack(spacing: 8) {
                Button("Show in Finder") { app.showInFinder(r.eventFolder) }
                Button("Done") { app.dismissDone() }.keyboardShortcut(.defaultAction)
            }
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity)
    }
}
