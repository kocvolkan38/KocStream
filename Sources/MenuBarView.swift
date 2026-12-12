import SwiftUI
import AppKit

private struct FullWidthSegmentedControl<T: Hashable>: View {
    let items: [T]
    let title: (T) -> String
    @Binding var selection: T

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.self) { item in
                let isSelected = (selection == item)
                Button(action: { selection = item }) {
                    Text(title(item))
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(isSelected ? Color.accentColor : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.08))
        )
    }
}

struct MenuBarView: View {
    @ObservedObject var manager: StreamManager

    private let labelWidth: CGFloat = 80
    private let controlWidth: CGFloat = 240

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            headerSection
            Divider()
            connectionSection
            Divider()
            displaySection
            Divider()
            streamSection
            advancedSection

            if let error = manager.lastError {
                errorBanner(error)
            }

            Divider()
            footerSection
        }
        .padding(16)
        .frame(width: 360, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            manager.refreshIP()
            manager.httpPortText = "\(manager.httpPort)"
            manager.wsPortText = "\(manager.wsPort)"
        }
    }

    private var headerSection: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(manager.isRunning ? Color.green.opacity(0.18) : Color.primary.opacity(0.08))
                    .frame(width: 36, height: 36)
                if let url = Bundle.main.url(forResource: "HeaderLogo", withExtension: "png"),
                   let nsImg = NSImage(contentsOf: url) {
                    Image(nsImage: nsImg)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 22, height: 22)
                        .foregroundStyle(manager.isRunning ? Color.green : Color.primary)
                } else {
                    Image(systemName: manager.isRunning ? "display.2" : "display")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(manager.isRunning ? .green : .primary)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("KocStream")
                    .font(.headline)
                HStack(spacing: 5) {
                    Circle()
                        .fill(manager.isRunning ? Color.green : Color.gray)
                        .frame(width: 7, height: 7)
                    Text(statusSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Button(action: { manager.toggle() }) {
                Text(manager.isRunning ? "Durdur" : "Başlat")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(minWidth: 66)
            }
            .buttonStyle(.borderedProminent)
            .tint(manager.isRunning ? .red : .accentColor)
            .controlSize(.regular)
        }
    }

    private var statusSubtitle: String {
        if !manager.isRunning {
            return "Hazır • \(manager.activeResolutionLabel)"
        }
        if manager.connectedClients == 0 {
            return "Yayında • \(manager.activeResolutionLabel)"
        }
        return "Yayında • \(manager.connectedClients) cihaz • \(manager.activeResolutionLabel)"
    }

    private var connectionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bağlantı Adresi")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(manager.streamURL)
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 4)
                Button(action: copyURL) {
                    Image(systemName: manager.copiedFeedback ? "checkmark" : "doc.on.doc")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .help("Adresi kopyala")

                Button(action: {
                    if let url = URL(string: manager.streamURL) {
                        NSWorkspace.shared.open(url)
                    }
                }) {
                    Image(systemName: "safari")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .help("Tarayıcıda aç")

                Button(action: { withAnimation(.easeInOut(duration: 0.15)) { manager.showQR.toggle() } }) {
                    Image(systemName: "qrcode")
                        .frame(width: 22, height: 22)
                        .foregroundStyle(manager.showQR ? Color.accentColor : Color.primary)
                }
                .buttonStyle(.borderless)
                .help("QR kodu göster / gizle")
            }

            if manager.showQR, let qrImage = QRCodeGenerator.generate(from: manager.streamURL, size: 160) {
                HStack {
                    Spacer()
                    VStack(spacing: 4) {
                        Image(nsImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 148, height: 148)
                            .padding(8)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        Text("Tabletten kamerayla okutun")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.top, 4)
            }
        }
    }

    private var displaySection: some View {
        VStack(alignment: .leading, spacing: 9) {
            FullWidthSegmentedControl(
                items: DisplayArrangementMode.allCases,
                title: { $0.title },
                selection: $manager.arrangementMode
            )

            if manager.arrangementMode == .extend {
                HStack(spacing: 8) {
                    Text("Konum")
                        .font(.subheadline)
                        .frame(width: labelWidth, alignment: .leading)
                    FullWidthSegmentedControl(
                        items: DisplayPosition.allCases,
                        title: { $0.title },
                        selection: $manager.displayPosition
                    )
                    .frame(width: controlWidth)
                }
            }

            HStack(spacing: 8) {
                Text("Yön")
                    .font(.subheadline)
                    .frame(width: labelWidth, alignment: .leading)
                FullWidthSegmentedControl(
                    items: OrientationMode.allCases,
                    title: { $0.title },
                    selection: $manager.orientationMode
                )
                .frame(width: controlWidth)
            }

            HStack(spacing: 8) {
                Text("Oran")
                    .font(.subheadline)
                    .frame(width: labelWidth, alignment: .leading)
                FullWidthSegmentedControl(
                    items: AspectRatioPreset.allCases,
                    title: { $0.rawValue },
                    selection: $manager.aspectRatio
                )
                .frame(width: controlWidth)
            }

            HStack(spacing: 8) {
                Text("Çözünürlük")
                    .font(.subheadline)
                    .frame(width: labelWidth, alignment: .leading)
                Menu {
                    ForEach(Array(manager.availableResolutions.enumerated()), id: \.offset) { idx, preset in
                        Button(action: { manager.selectedResolutionIndex = idx }) {
                            if idx == manager.selectedResolutionIndex {
                                Label(preset.label(portrait: manager.effectivePortrait), systemImage: "checkmark")
                            } else {
                                Text(preset.label(portrait: manager.effectivePortrait))
                            }
                        }
                    }
                } label: {
                    HStack {
                        Text(manager.activeResolutionPreset.label(portrait: manager.effectivePortrait))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.primary)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.secondary)
                    }
                    .padding(.horizontal, 10)
                    .frame(width: controlWidth, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    )
                    .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: controlWidth)
            }
        }
    }

    private var streamSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text("FPS")
                    .font(.subheadline)
                    .frame(width: labelWidth, alignment: .leading)
                FullWidthSegmentedControl(
                    items: StreamManager.fpsOptions,
                    title: { "\($0)" },
                    selection: $manager.fps
                )
                .frame(width: controlWidth)
            }

            HStack(spacing: 8) {
                Text("Kalite")
                    .font(.subheadline)
                    .frame(width: labelWidth, alignment: .leading)
                FullWidthSegmentedControl(
                    items: QualityPreset.allCases,
                    title: { $0.title },
                    selection: $manager.quality
                )
                .frame(width: controlWidth)
            }

            HStack {
                Text("Fare imlecini göster")
                    .font(.subheadline)
                Spacer()
                Toggle("", isOn: $manager.captureCursor)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }

            HStack {
                Text("Dokunmatik kontrol (Mouse)")
                    .font(.subheadline)
                Spacer()
                Toggle("", isOn: $manager.touchControlEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }

            if manager.touchControlEnabled && !manager.isAccessibilityTrusted {
                HStack(spacing: 6) {
                    Image(systemName: "hand.tap")
                        .foregroundStyle(.orange)
                        .font(.caption)
                    Text("Mouse için Erişilebilirlik izni gerekli")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("İzin Ver") {
                        manager.requestAccessibilityPermission()
                    }
                    .controlSize(.small)
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 8)
                .background(Color.orange.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    private var advancedSection: some View {
        DisclosureGroup("Gelişmiş Ayarlar", isExpanded: $manager.showAdvanced) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        Text("HTTP:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("8080", text: $manager.httpPortText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 60)
                            .font(.system(.caption, design: .monospaced))
                    }
                    HStack(spacing: 4) {
                        Text("WS:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("8082", text: $manager.wsPortText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 60)
                            .font(.system(.caption, design: .monospaced))
                    }
                    Spacer()
                    Button("Uygula") {
                        applyPorts()
                    }
                    .controlSize(.small)
                }

                HStack {
                    Text("Oturum açılışında başlat")
                        .font(.caption)
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { manager.launchAtLogin },
                        set: { manager.setLaunchAtLogin($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                }

                HStack {
                    Text("Açılışta yayını otomatik başlat")
                        .font(.caption)
                    Spacer()
                    Toggle("", isOn: $manager.autoStartStream)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }
            }
            .padding(.top, 6)
        }
        .font(.subheadline)
    }

    private func errorBanner(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.caption)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if manager.isPermissionError {
                    Button("Ekran Kaydı İznini Aç") {
                        manager.openScreenRecordingSettings()
                    }
                    .controlSize(.small)
                } else if manager.isAccessibilityError {
                    Button("Erişilebilirlik İznini Aç") {
                        manager.openAccessibilitySettings()
                    }
                    .controlSize(.small)
                }
                Spacer()
                Button("Kapat") {
                    manager.lastError = nil
                    manager.isPermissionError = false
                    manager.isAccessibilityError = false
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
        }
        .padding(8)
        .background(Color.orange.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var footerSection: some View {
        HStack {
            Spacer()
            Button("Çıkış") {
                manager.stop()
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.borderless)
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }

    private func copyURL() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(manager.streamURL, forType: .string)
        manager.copiedFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            manager.copiedFeedback = false
        }
    }

    private func applyPorts() {
        var changed = false
        if let h = Int(manager.httpPortText), (1024...65535).contains(h), h != manager.httpPort {
            manager.httpPort = h
            changed = true
        }
        if let w = Int(manager.wsPortText), (1024...65535).contains(w), w != manager.wsPort {
            manager.wsPort = w
            changed = true
        }
        if changed {
            manager.restartServersAndStream()
        }
    }
}
