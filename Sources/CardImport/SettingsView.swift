import SwiftUI
import CardImportCore

struct SettingsView: View {
    @Bindable var app: AppController

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                section("Camera brands to detect") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach(CameraBrand.allCases, id: \.self) { brand in
                            Toggle(isOn: brandBinding(brand)) {
                                HStack {
                                    Text(Fmt.brand(brand))
                                    Spacer()
                                    Text(Fmt.brandHint(brand)).font(.system(size: 11)).foregroundStyle(.tertiary)
                                }
                            }
                            .toggleStyle(.checkbox)
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).stroke(Color.primary.opacity(0.1)))
                        }
                    }
                    Text("Cards from unchecked brands are ignored. Enable Other (DCIM) to detect any standard camera card.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                section("Defaults") {
                    line("Default destination") {
                        Text(app.preferences.destinationPath ?? "Not set").foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                        Button("Choose…") {
                            let start = app.preferences.destinationPath.map { URL(fileURLWithPath: $0) }
                            if let url = app.chooseFolder(startingAt: start) {
                                if case .review(let m) = app.phase {
                                    app.setDestination(url, for: m)
                                } else {
                                    app.updatePreferences { $0.destinationPath = url.path }
                                }
                            }
                            app.showPopover()
                        }
                    }
                    line("Backup drive (optional)") {
                        Text(app.preferences.secondaryDestinationPath ?? "Off").foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                        if app.preferences.secondaryDestinationPath != nil {
                            Button("Clear") {
                                if case .review(let m) = app.phase {
                                    app.setSecondaryDestination(nil, for: m)
                                } else {
                                    app.updatePreferences { $0.secondaryDestinationPath = nil }
                                }
                            }
                            .controlSize(.small)
                        }
                        Button(app.preferences.secondaryDestinationPath == nil ? "Add…" : "Change…") {
                            let start = app.preferences.secondaryDestinationPath.map { URL(fileURLWithPath: $0) }
                            if let url = app.chooseFolder(startingAt: start) {
                                if case .review(let m) = app.phase {
                                    app.setSecondaryDestination(url, for: m)
                                } else {
                                    app.updatePreferences { $0.secondaryDestinationPath = url.path }
                                }
                            }
                            app.showPopover()
                        }
                    }
                    line("Folder layout") {
                        Picker("", selection: Binding(get: { app.preferences.folderLayout },
                                                      set: { v in app.updatePreferences { $0.folderLayout = v } })) {
                            ForEach(FolderLayoutPreset.allCases, id: \.self) { preset in
                                Text(Fmt.folderLayout(preset)).tag(preset)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(maxWidth: 270)
                    }
                    line("Smart cluster gap") {
                        Slider(value: Binding(get: { app.preferences.clusterGapHours },
                                              set: { v in app.updatePreferences { $0.clusterGapHours = v } }),
                               in: 6...168, step: 6)
                            .frame(width: 160)
                        Text("\(Int(app.preferences.clusterGapHours)) hours").monospacedDigit().frame(width: 70, alignment: .trailing)
                    }
                }

                if app.googleConfig != nil {
                    section("Time anchor") {
                        line("Google Photos") {
                            if app.googleConnected, let email = app.preferences.googleAccountEmail {
                                Text(email).font(.caption).foregroundStyle(.secondary)
                                Button("Disconnect") { app.disconnectGoogle() }.controlSize(.small)
                            } else {
                                Text("Not connected. Connect from Adjust time.").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                section("Behavior") {
                    toggle("Open panel automatically when a card is mounted", \.autoOpenPanel)
                    toggle("Launch at login", \.launchAtLogin)
                    toggle("Eject card when done", \.ejectWhenDone)
                    toggle("Also adjust video dates when shifting camera clock", \.shiftVideoTimestamps)
                    toggle("Include drone and action-cam proxy files (.LRF, .LRV)", \.includeProxies)
                    Text("Delete after import is always off by default and is chosen per import.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Divider()

                HStack(spacing: 10) {
                    Button("Quit Card Import") { app.quit() }
                        .buttonStyle(.bordered)
                    if let version = appVersion {
                        Text("v\(version)")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Button("Done") { app.showingSettings = false }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(14)
        }
    }

    private var appVersion: String? {
        guard let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
              !version.isEmpty else {
            return nil
        }
        return version
    }

    private func brandBinding(_ brand: CameraBrand) -> Binding<Bool> {
        Binding(get: { app.preferences.enabledBrands.contains(brand) },
                set: { on in app.updatePreferences { p in
                    if on { p.enabledBrands.insert(brand) } else { p.enabledBrands.remove(brand) }
                } })
    }

    private func toggle(_ title: String, _ key: WritableKeyPath<Preferences, Bool>) -> some View {
        Toggle(title, isOn: Binding(get: { app.preferences[keyPath: key] },
                                    set: { v in app.updatePreferences { $0[keyPath: key] = v } }))
            .toggleStyle(.checkbox)
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.system(size: 11.5, weight: .semibold)).kerning(0.4).foregroundStyle(.secondary)
            content()
        }
    }

    private func line<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer()
            content()
        }
        .padding(.vertical, 4)
    }
}
