import SwiftUI
import AppKit

struct MenuBarView: View {
    @ObservedObject var manager: StreamManager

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
                    .fill(manager.isRunning ? Color.green.opacity(0.18) : Color.secondary.opacity(0.14))
                    .frame(width: 34, height: 34)
                Image(systemName: manager.isRunning ? "display.2" : "display")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(manager.isRunning ? .green : .secondary)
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
            Picker("", selection: $manager.arrangementMode) {
                ForEach(DisplayArrangementMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)

            if manager.arrangementMode == .extend {
                HStack(spacing: 8) {
                    Text("Konum")
                        .font(.subheadline)
                        .frame(width: 82, alignment: .leading)
                    Picker("", selection: $manager.displayPosition) {
                        ForEach(DisplayPosition.allCases) { pos in
                            Text(pos.title).tag(pos)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: .infinity)
                }
            }

            HStack(spacing: 8) {
                Text("Yön")
                    .font(.subheadline)
                    .frame(width: 82, alignment: .leading)
                Picker("", selection: $manager.orientationMode) {
                    ForEach(OrientationMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: .infinity)
            }

            HStack(spacing: 8) {
                Text("Oran")
                    .font(.subheadline)
                    .frame(width: 82, alignment: .leading)
                Picker("", selection: $manager.aspectRatio) {
                    ForEach(AspectRatioPreset.allCases) { preset in
                        Text(preset.rawValue).tag(preset)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: .infinity)
            }

            HStack(spacing: 8) {
                Text("Çözünürlük")
                    .font(.subheadline)
                    .frame(width: 82, alignment: .leading)
                Picker("", selection: $manager.selectedResolutionIndex) {
                    ForEach(Array(manager.availableResolutions.enumerated()), id: \.offset) { idx, preset in
                        Text(preset.label(portrait: manager.effectivePortrait)).tag(idx)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var streamSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text("FPS")
                    .font(.subheadline)
                    .frame(width: 82, alignment: .leading)
                Picker("", selection: $manager.fps) {
                    ForEach(StreamManager.fpsOptions, id: \.self) { fps in
                        Text("\(fps)").tag(fps)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: .infinity)
            }

            HStack(spacing: 8) {
                Text("Kalite")
                    .font(.subheadline)
                    .frame(width: 74, alignment: .leading)
                Picker("", selection: $manager.quality) {
                    ForEach(QualityPreset.allCases) { q in
                        Text(q.title).tag(q)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(maxWidth: .infinity)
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
