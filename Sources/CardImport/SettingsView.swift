import SwiftUI
import CardImportCore

/// Candidate A: Native macOS Sidebar Settings (710 × 470) with translucent left navigation rail
/// and grouped inset cards on the right.
struct SettingsView: View {
    @Bindable var app: AppController
    @State private var draftGapHours: Double?

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detailPane
        }
        .frame(width: 710, height: 470)
        .onExitCommand { app.closeSettings() }
    }

    // MARK: Left Sidebar (206 pt)

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 3) {
                ForEach(SettingsTab.allCases) { tab in
                    sidebarButton(tab)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 14)

            Spacer(minLength: 0)

            Divider()
                .padding(.horizontal, 10)

            VStack(alignment: .leading, spacing: 3) {
                Text("CardDock v\(app.currentAppVersion.description)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 5) {
                    Circle()
                        .fill(sidebarStatusDot)
                        .frame(width: 6.5, height: 6.5)
                    Text(sidebarStatusText)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .frame(width: 206)
        .frame(maxHeight: .infinity)
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    private func sidebarButton(_ tab: SettingsTab) -> some View {
        let active = app.selectedSettingsTab == tab
        return Button {
            app.selectedSettingsTab = tab
        } label: {
            HStack(spacing: 9) {
                Image(systemName: tab.icon)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                Text(tab.title)
                    .font(.system(size: 13, weight: active ? .semibold : .medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if tab == .updates, app.availableRelease != nil {
                    Circle()
                        .fill(active ? Color.white : Color.accentColor)
                        .frame(width: 7, height: 7)
                }
            }
            .foregroundStyle(active ? Color.white : Color.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(active ? Color.accentColor : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }

    private var sidebarStatusDot: Color {
        switch app.updateState {
        case .available, .downloading: return .accentColor
        case .failed: return .orange
        default: return .green
        }
    }

    private var sidebarStatusText: String {
        switch app.updateState {
        case .available(let r): return "\(r.tagName) available"
        case .downloading: return "Downloading update…"
        case .checking: return "Checking updates…"
        case .upToDate: return "Up to date"
        case .failed: return "Update check failed"
        case .idle: return "Ready"
        }
    }

    // MARK: Right Detail Pane (504 pt)

    private var detailPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch app.selectedSettingsTab {
                case .cameras: camerasPane
                case .folders: foldersPane
                case .workflow: workflowPane
                case .updates: updatesPane
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Pane 1 — Cameras

    private var camerasPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                paneHeader("Cameras & Drones",
                           subtitle: "CardDock watches for cards from your selected kit and ignores unrelated drives.")
                Spacer(minLength: 8)
                Button(app.preferences.enabledBrands.count == CameraBrand.allCases.count ? "Clear" : "Select all") {
                    app.updatePreferences { p in
                        if p.enabledBrands.count == CameraBrand.allCases.count {
                            p.enabledBrands.removeAll()
                        } else {
                            p.enabledBrands = Set(CameraBrand.allCases)
                        }
                    }
                }
                .buttonStyle(.link)
                .font(.system(size: 11.5))
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(CameraBrand.allCases, id: \.self) { brand in
                    brandCard(brand)
                }
            }

            Text("Enable Other (DCIM) to detect Panasonic Lumix, Leica, OM System, Ricoh, or any standard camera card.")
                .font(.caption)
                .foregroundStyle(.secondary)

            insetGroup {
                insetRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("First-time camera setup")
                            .font(.system(size: 12.5, weight: .medium))
                        Text("Walk through selecting your kit and default destination again")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button("Re-run Setup…") {
                        app.rerunOnboarding()
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    private func brandCard(_ brand: CameraBrand) -> some View {
        let on = app.preferences.enabledBrands.contains(brand)
        return Button {
            app.updatePreferences { p in
                if on { p.enabledBrands.remove(brand) } else { p.enabledBrands.insert(brand) }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(on ? Color.accentColor : Color.secondary.opacity(0.6))
                VStack(alignment: .leading, spacing: 1) {
                    Text(Fmt.brand(brand))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(Fmt.brandHint(brand))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(on ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(on ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.1), lineWidth: on ? 1.4 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: Pane 2 — Folders & Backup

    private var foldersPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            paneHeader("Folders & Backup",
                       subtitle: "Choose where event folders are created and how RAW, JPG, and video clips are organized.")

            insetGroup {
                insetRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Default destination")
                            .font(.system(size: 12.5, weight: .medium))
                        Text(app.preferences.destinationPath ?? "Not set")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 8)
                    Button("Choose…") {
                        let start = app.preferences.destinationPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
                        if let url = app.chooseFolder(startingAt: start) {
                            app.setPrimaryDestination(url)
                        }
                        app.openSettings(tab: .folders)
                    }
                    .controlSize(.small)
                }

                Divider().padding(.leading, 12)

                insetRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Simultaneous backup drive")
                            .font(.system(size: 12.5, weight: .medium))
                        Text(app.preferences.secondaryDestinationPath ?? "Off — copy to primary destination only")
                            .font(.system(size: 11, design: app.preferences.secondaryDestinationPath == nil ? .default : .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if let error = app.backupFolderError {
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 2)
                        }
                    }
                    Spacer(minLength: 8)
                    if app.preferences.secondaryDestinationPath != nil {
                        Button("Clear") {
                            app.setSecondaryDestinationFromSettings(nil)
                        }
                        .controlSize(.small)
                    }
                    Button(app.preferences.secondaryDestinationPath == nil ? "Add…" : "Change…") {
                        let start = app.preferences.secondaryDestinationPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
                        if let url = app.chooseFolder(startingAt: start) {
                            app.setSecondaryDestinationFromSettings(url)
                        }
                        app.openSettings(tab: .folders)
                    }
                    .controlSize(.small)
                }

                Divider().padding(.leading, 12)

                insetRow {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            Text("Folder layout")
                                .font(.system(size: 12.5, weight: .medium))
                            Spacer(minLength: 8)
                            Picker("", selection: Binding(get: { app.preferences.folderLayout },
                                                          set: { v in app.updatePreferences { $0.folderLayout = v } })) {
                                ForEach(FolderLayoutPreset.allCases, id: \.self) { preset in
                                    Text(layoutOptionTitle(preset)).tag(preset)
                                }
                            }
                            .labelsHidden()
                            .controlSize(.small)
                            .fixedSize()
                        }
                        Text(layoutPreviewHint)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            insetGroup {
                insetRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Include proxy files (.LRF, .LRV)")
                            .font(.system(size: 12.5, weight: .medium))
                        Text("DJI .LRF proxies still generate preview thumbnails when off")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Toggle("", isOn: prefBinding(\.includeProxies))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }
        }
    }

    private func layoutOptionTitle(_ preset: FolderLayoutPreset) -> String {
        switch preset {
        case .flatEvent: return "Flat Event"
        case .yearGrouped: return "Grouped by Year"
        case .splitRawJpg: return "Split RAW & JPG"
        }
    }

    private var layoutPreviewHint: String {
        switch app.preferences.folderLayout {
        case .flatEvent: return "2026-11-14 Event / Photos, Videos"
        case .yearGrouped: return "2026 / 2026-11-14 Event / Photos, Videos"
        case .splitRawJpg: return "2026-11-14 Event / Photos/RAW, JPG, Videos"
        }
    }

    // MARK: Pane 3 — Workflow

    private var workflowPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            paneHeader("Import & Clock Workflow",
                       subtitle: "Control how CardDock groups shoots, shifts clocks, and finishes transfers.")

            insetGroup {
                insetRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Smart cluster gap")
                            .font(.system(size: 12.5, weight: .medium))
                        Text("Hours of break separating one shoot from the next")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Slider(value: Binding(get: { draftGapHours ?? app.preferences.clusterGapHours },
                                          set: { draftGapHours = $0 }),
                           in: 6...168, step: 6) { editing in
                        if !editing, let v = draftGapHours {
                            draftGapHours = nil
                            if v != app.preferences.clusterGapHours {
                                app.updatePreferences { $0.clusterGapHours = v }
                            }
                        }
                    }
                        .frame(width: 130)
                        .controlSize(.small)
                    Text("\(Int(draftGapHours ?? app.preferences.clusterGapHours)) h")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .frame(width: 40, alignment: .trailing)
                }

                Divider().padding(.leading, 12)

                switchRow("Open panel automatically on card insert",
                          subtitle: "Shows the review window as soon as a matching card mounts",
                          keyPath: \.autoOpenPanel)

                Divider().padding(.leading, 12)

                switchRow("Eject card automatically when done",
                          subtitle: "Safely unmounts your card after verified imports succeed",
                          keyPath: \.ejectWhenDone)

                Divider().padding(.leading, 12)

                switchRow("Also adjust video dates when shifting clock",
                          subtitle: "Updates MP4/MOV/INSV container headers & file dates on copies",
                          keyPath: \.shiftVideoTimestamps)
            }

            if app.googleConfig != nil {
                insetGroup {
                    insetRow {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Google Photos time anchor")
                                .font(.system(size: 12.5, weight: .medium))
                            Text(app.googleConnected
                                 ? "Connected as \(app.preferences.googleAccountEmail ?? "Google account")"
                                 : "Not connected — connect from Camera Clock → Adjust…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        if app.googleConnected {
                            Button("Disconnect") { app.disconnectGoogle() }
                                .controlSize(.small)
                        }
                    }
                }
            }

            Text("Delete from card after import is always off by default and must be opted into per import.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onChange(of: app.preferences.clusterGapHours) { _, _ in
            draftGapHours = nil
        }
        .onDisappear {
            if let v = draftGapHours {
                draftGapHours = nil
                if v != app.preferences.clusterGapHours {
                    app.updatePreferences { $0.clusterGapHours = v }
                }
            }
        }
    }

    // MARK: Pane 4 — Updates & App

    private var updatesPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            paneHeader("Updates & App",
                       subtitle: "Keep CardDock up to date from GitHub Releases and configure startup behavior.")

            insetGroup {
                switchRow("Launch CardDock at login",
                          subtitle: "Starts quietly in your menu bar when you sign in to your Mac",
                          keyPath: \.launchAtLogin)

                Divider().padding(.leading, 12)

                switchRow("Automatically check for updates",
                          subtitle: "Checks GitHub Releases daily and verifies downloads via SHA-256",
                          keyPath: \.automaticallyCheckForUpdates)

                Divider().padding(.leading, 12)

                insetRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("CardDock v\(app.currentAppVersion.description)")
                            .font(.system(size: 12.5, weight: .medium))
                        Text(updateStatusText)
                            .font(.caption)
                            .foregroundStyle(updateStatusColor)
                    }
                    Spacer(minLength: 8)
                    if case .checking = app.updateState {
                        ProgressView().controlSize(.small)
                    } else if case .downloading = app.updateState {
                        ProgressView().controlSize(.small)
                        Text("Downloading…").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Button("Check Now") { app.checkForUpdates(manual: true) }
                            .controlSize(.small)
                    }
                }

                if case .available(let release) = app.updateState {
                    Divider().padding(.leading, 12)
                    insetRow {
                        Text("Release \(release.tagName) ready")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                        Spacer(minLength: 8)
                        Button("Release Notes") { app.openReleasePage(release) }
                            .controlSize(.small)
                        Button("Download & Open DMG") { app.downloadAndOpenUpdate(release) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                    }
                }
            }

            HStack {
                Spacer()
                Button("Quit CardDock") { app.quit() }
                    .buttonStyle(.bordered)
            }
        }
    }

    // MARK: Helpers

    private func paneHeader(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 16, weight: .bold))
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func insetGroup<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.09)))
    }

    private func insetRow<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 10) {
            content()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func switchRow(_ title: String, subtitle: String, keyPath: WritableKeyPath<Preferences, Bool>) -> some View {
        insetRow {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: prefBinding(keyPath))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }

    private func prefBinding(_ key: WritableKeyPath<Preferences, Bool>) -> Binding<Bool> {
        Binding(get: { app.preferences[keyPath: key] },
                set: { v in app.updatePreferences { $0[keyPath: key] = v } })
    }

    private var updateStatusText: String {
        switch app.updateState {
        case .idle:
            if let last = app.preferences.lastUpdateCheckAt {
                return "Last checked \(Fmt.ago(last))"
            }
            return "Checks GitHub Releases for newer versions"
        case .checking:
            return "Checking GitHub Releases…"
        case .upToDate:
            return "You're up to date."
        case .available(let release):
            return "CardDock \(release.tagName) is available."
        case .downloading(let release):
            return "Downloading and verifying \(release.tagName)…"
        case .failed(let message):
            return message
        }
    }

    private var updateStatusColor: Color {
        switch app.updateState {
        case .available: return .accentColor
        case .failed: return .red
        case .upToDate: return .green
        default: return .secondary
        }
    }
}
