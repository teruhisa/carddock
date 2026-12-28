import SwiftUI
import CardImportCore

/// First-launch onboarding flow: lets users choose their camera/drone brands and optional default folder
/// instead of shipping hardcoded brand defaults.
struct OnboardingView: View {
    @Bindable var app: AppController
    @State private var selectedBrands: Set<CameraBrand> = []
    @State private var destinationURL: URL?

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(Color.accentColor.opacity(0.14))
                        .frame(width: 44, height: 44)
                    Image(systemName: "sdcard.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
                Text("Welcome to Card Import")
                    .font(.system(size: 16, weight: .bold))
                Text("Choose the cameras and drones you shoot with. Card Import will watch for those cards automatically.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 14)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("YOUR CAMERAS & DRONES")
                                .font(.system(size: 10.5, weight: .bold))
                                .kerning(0.4)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button(selectedBrands.count == CameraBrand.allCases.count ? "Clear" : "Select all") {
                                if selectedBrands.count == CameraBrand.allCases.count {
                                    selectedBrands.removeAll()
                                } else {
                                    selectedBrands = Set(CameraBrand.allCases)
                                }
                            }
                            .buttonStyle(.link)
                            .font(.system(size: 11))
                        }

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                            ForEach(CameraBrand.allCases, id: \.self) { brand in
                                brandTile(brand)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("DEFAULT DESTINATION")
                                .font(.system(size: 10.5, weight: .bold))
                                .kerning(0.4)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("optional")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                        }

                        HStack(spacing: 8) {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(destinationURL?.lastPathComponent ?? "Choose where event folders go")
                                    .font(.system(size: 12, weight: destinationURL == nil ? .regular : .semibold))
                                    .foregroundStyle(destinationURL == nil ? .secondary : .primary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                if let path = destinationURL?.path {
                                    Text(path)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                            Spacer(minLength: 4)
                            Button(destinationURL == nil ? "Choose…" : "Change…") {
                                if let url = app.chooseFolder(startingAt: destinationURL) {
                                    destinationURL = url
                                }
                                app.showPopover()
                            }
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.1)))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            }

            Divider()

            HStack {
                Text(selectedBrands.isEmpty
                     ? "Pick at least one camera to continue"
                     : "You can change these anytime in Settings.")
                    .font(.system(size: 11))
                    .foregroundStyle(selectedBrands.isEmpty ? Color.orange : Color.secondary)
                Spacer()
                Button("Get Started") {
                    app.completeOnboarding(brands: selectedBrands, destination: destinationURL)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(selectedBrands.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color.primary.opacity(0.03))
        }
        .onAppear {
            selectedBrands = app.preferences.enabledBrands
            destinationURL = app.preferences.destinationPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
        }
    }

    private func brandTile(_ brand: CameraBrand) -> some View {
        let on = selectedBrands.contains(brand)
        return Button {
            if on { selectedBrands.remove(brand) } else { selectedBrands.insert(brand) }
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
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(on ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(on ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: on ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}
