import Foundation
import Network

final class HTTPServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.volkankoc.kocstream.http", qos: .userInitiated)
    private var listener: NWListener?
    private var cancelSemaphore: DispatchSemaphore?
    private let wsPort: Int
    private let onOrientationReport: @Sendable (Bool) -> Void

    init(wsPort: Int, onOrientationReport: @escaping @Sendable (Bool) -> Void) {
        self.wsPort = wsPort
        self.onOrientationReport = onOrientationReport
    }

    func start(port: Int, onError: @escaping @Sendable (String) -> Void) throws {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else {
            throw NSError(domain: "HTTPServer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Geçersiz HTTP portu: \(port)"])
        }

        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true

        let listener = try NWListener(using: parameters, on: nwPort)
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed(let error):
                onError("HTTP sunucusu hatası (port \(port)): \(error.localizedDescription)")
                self?.cancelSemaphore?.signal()
            case .cancelled:
                self?.cancelSemaphore?.signal()
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.handleConnection(connection)
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    func stop() {
        var sem: DispatchSemaphore?
        queue.sync {
            if let activeListener = listener {
                let s = DispatchSemaphore(value: 0)
                self.cancelSemaphore = s
                sem = s
                activeListener.cancel()
                self.listener = nil
            }
        }
        _ = sem?.wait(timeout: .now() + 1.0)
        queue.sync {
            self.cancelSemaphore = nil
        }
    }

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, error in
            guard let self else {
                connection.cancel()
                return
            }
            if error != nil || data == nil {
                connection.cancel()
                return
            }
            let requestText = String(data: data ?? Data(), encoding: .utf8) ?? ""
            let firstLine = requestText.components(separatedBy: "\r\n").first ?? ""
            let parts = firstLine.split(separator: " ")
            let fullTarget = parts.count >= 2 ? String(parts[1]) : "/"
            let targetComponents = fullTarget.components(separatedBy: "?")
            let path = targetComponents.first ?? "/"
            let query = targetComponents.count > 1 ? targetComponents[1] : ""

            let responseData: Data
            if path == "/" || path == "/index.html" {
                let html = self.viewerHTML()
                responseData = self.buildResponse(status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8))
            } else if path == "/orientation" {
                let isPortrait = query.contains("portrait=1") || query.contains("portrait=true")
                self.onOrientationReport(isPortrait)
                responseData = self.buildResponse(status: "200 OK", contentType: "application/json; charset=utf-8", body: Data("{\"ok\":true}".utf8))
            } else {
                responseData = self.buildResponse(status: "404 Not Found", contentType: "text/plain; charset=utf-8", body: Data("Not Found".utf8))
            }

            connection.send(content: responseData, completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }

    private func buildResponse(status: String, contentType: String, body: Data) -> Data {
        var header = "HTTP/1.1 \(status)\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Cache-Control: no-cache\r\n"
        header += "Connection: close\r\n\r\n"
        var result = Data(header.utf8)
        result.append(body)
        return result
    }

    private func viewerHTML() -> String {
        return """
        <!DOCTYPE html>
        <html lang="tr">
        <head>
          <meta charset="UTF-8">
          <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
          <title>KocStream — İkinci Ekran</title>
          <style>
            * { margin: 0; padding: 0; box-sizing: border-box; }
            html, body {
              width: 100%; height: 100%; background: #000; overflow: hidden;
              font-family: -apple-system, BlinkMacSystemFont, sans-serif;
            }
            #stage {
              position: fixed; inset: 0;
              width: 100vw; height: 100vh;
              overflow: hidden; background: #000;
              touch-action: none;
              -webkit-user-select: none; user-select: none;
            }
            #screen-img {
              position: absolute; inset: 0;
              width: 100%; height: 100%;
              max-width: 100%; max-height: 100%;
              object-fit: contain; display: block;
              pointer-events: none;
              -webkit-user-drag: none;
            }
            #fs-btn {
              position: fixed; top: 12px; right: 12px; z-index: 20;
              background: rgba(0, 0, 0, 0.65); color: #fff; border: 1px solid rgba(255,255,255,0.25);
              padding: 10px 14px; border-radius: 8px; font-size: 14px; font-weight: 600;
              backdrop-filter: blur(8px); -webkit-backdrop-filter: blur(8px); cursor: pointer;
            }
            #status-pill {
              position: fixed; bottom: 14px; left: 50%; transform: translateX(-50%); z-index: 20;
              background: rgba(0, 0, 0, 0.7); color: #ddd; border: 1px solid rgba(255,255,255,0.2);
              padding: 6px 14px; border-radius: 999px; font-size: 13px;
              pointer-events: none;
              transition: opacity 0.3s;
            }
          </style>
        </head>
        <body>
          <div id="stage">
            <img id="screen-img" alt="" decoding="sync" />
            <button id="fs-btn" onclick="toggleFullScreen()">Tam Ekran</button>
            <div id="status-pill">Bağlanıyor...</div>
          </div>
          <script>
            const stage = document.getElementById('stage');
            const screenImg = document.getElementById('screen-img');
            const fsBtn = document.getElementById('fs-btn');
            const statusPill = document.getElementById('status-pill');
            const wsUrl = `ws://${window.location.hostname}:\(wsPort)`;

            let ws = null;
            let currentUrl = null;
            let decoding = false;
            let pendingBlob = null;
            let lastPortrait = null;
            let orientTimer = null;

            function detectPortrait() {
              if (window.screen && window.screen.orientation && window.screen.orientation.type) {
                return window.screen.orientation.type.startsWith('portrait');
              }
              if (window.matchMedia) {
                return window.matchMedia('(orientation: portrait)').matches;
              }
              return window.innerHeight > window.innerWidth;
            }

            function sendOrientation(immediate) {
              const isPortrait = detectPortrait();
              if (!immediate && isPortrait === lastPortrait) return;
              clearTimeout(orientTimer);
              const dispatch = () => {
                lastPortrait = isPortrait;
                if (ws && ws.readyState === WebSocket.OPEN) {
                  ws.send(JSON.stringify({ type: 'orientation', portrait: isPortrait }));
                }
                fetch('/orientation?portrait=' + (isPortrait ? '1' : '0'), { cache: 'no-store' }).catch(() => {});
              };
              if (immediate) { dispatch(); } else { orientTimer = setTimeout(dispatch, 250); }
            }

            function renderBlob(blob) {
              if (decoding) {
                pendingBlob = blob;
                return;
              }
              decoding = true;
              const nextUrl = URL.createObjectURL(blob);
              const preload = new Image();
              preload.onload = () => {
                const oldUrl = currentUrl;
                currentUrl = nextUrl;
                screenImg.src = nextUrl;
                if (oldUrl) URL.revokeObjectURL(oldUrl);
                statusPill.style.opacity = '0';
                decoding = false;
                if (pendingBlob) {
                  const next = pendingBlob;
                  pendingBlob = null;
                  renderBlob(next);
                }
              };
              preload.onerror = () => {
                URL.revokeObjectURL(nextUrl);
                decoding = false;
                if (pendingBlob) {
                  const next = pendingBlob;
                  pendingBlob = null;
                  renderBlob(next);
                }
              };
              preload.src = nextUrl;
            }

            // --- Touchpad / Touchscreen Gesture Mapping ---
            function sendInput(payload) {
              if (ws && ws.readyState === WebSocket.OPEN) {
                ws.send(JSON.stringify(payload));
              }
            }

            function clientToNormalized(clientX, clientY) {
              const rect = screenImg.getBoundingClientRect();
              const natW = screenImg.naturalWidth;
              const natH = screenImg.naturalHeight;
              if (!rect.width || !rect.height || !natW || !natH) return null;
              const videoAspect = natW / natH;
              const elemAspect = rect.width / rect.height;
              let drawW, drawH, offsetX, offsetY;
              if (videoAspect > elemAspect) {
                drawW = rect.width;
                drawH = rect.width / videoAspect;
                offsetX = rect.left;
                offsetY = rect.top + (rect.height - drawH) / 2;
              } else {
                drawH = rect.height;
                drawW = rect.height * videoAspect;
                offsetX = rect.left + (rect.width - drawW) / 2;
                offsetY = rect.top;
              }
              const nx = Math.min(1, Math.max(0, (clientX - offsetX) / drawW));
              const ny = Math.min(1, Math.max(0, (clientY - offsetY) / drawH));
              return { nx, ny };
            }

            let touchMode = 'none';
            let startX = 0, startY = 0, startTime = 0;
            let twoStartMidX = 0, twoStartMidY = 0, twoLastMidX = 0, twoLastMidY = 0;
            let twoStartDist = 0, twoLastPinchDist = 0;
            let twoGesture = 'none'; // 'none', 'scroll', 'pinch'
            let lastTapTime = 0, lastTapX = 0, lastTapY = 0;
            let singleTapTimer = null;

            stage.addEventListener('touchstart', (e) => {
              if (e.target === fsBtn) return;
              e.preventDefault();
              const now = performance.now();
              if (e.touches.length === 1) {
                const t = e.touches[0];
                touchMode = 'one';
                startX = t.clientX;
                startY = t.clientY;
                startTime = now;
              } else if (e.touches.length === 2) {
                clearTimeout(singleTapTimer);
                if (touchMode === 'drag') {
                  const pt = clientToNormalized(startX, startY);
                  if (pt) sendInput({ type: 'dragend', nx: pt.nx, ny: pt.ny });
                }
                const t0 = e.touches[0], t1 = e.touches[1];
                touchMode = 'two';
                twoGesture = 'none';
                startTime = now;
                twoStartMidX = (t0.clientX + t1.clientX) / 2;
                twoStartMidY = (t0.clientY + t1.clientY) / 2;
                twoLastMidX = twoStartMidX;
                twoLastMidY = twoStartMidY;
                twoStartDist = Math.hypot(t1.clientX - t0.clientX, t1.clientY - t0.clientY);
                twoLastPinchDist = twoStartDist;
              }
            }, { passive: false });

            stage.addEventListener('touchmove', (e) => {
              if (e.target === fsBtn) return;
              e.preventDefault();
              if (e.touches.length === 1 && (touchMode === 'one' || touchMode === 'drag')) {
                const t = e.touches[0];
                const dist = Math.hypot(t.clientX - startX, t.clientY - startY);
                if (touchMode === 'one' && dist > 10) {
                  clearTimeout(singleTapTimer);
                  touchMode = 'drag';
                  const startPt = clientToNormalized(startX, startY);
                  if (startPt) sendInput({ type: 'dragstart', nx: startPt.nx, ny: startPt.ny });
                }
                if (touchMode === 'drag') {
                  const pt = clientToNormalized(t.clientX, t.clientY);
                  if (pt) sendInput({ type: 'dragmove', nx: pt.nx, ny: pt.ny });
                }
              } else if (e.touches.length === 2 && touchMode === 'two') {
                const t0 = e.touches[0], t1 = e.touches[1];
                const midX = (t0.clientX + t1.clientX) / 2;
                const midY = (t0.clientY + t1.clientY) / 2;
                const curDist = Math.hypot(t1.clientX - t0.clientX, t1.clientY - t0.clientY);
                const pinchDelta = Math.abs(curDist - twoStartDist);
                const panDelta = Math.hypot(midX - twoStartMidX, midY - twoStartMidY);

                if (twoGesture === 'none') {
                  if (pinchDelta > 16 && pinchDelta > panDelta * 0.9) {
                    twoGesture = 'pinch';
                  } else if (panDelta > 10) {
                    twoGesture = 'scroll';
                  }
                }

                if (twoGesture === 'pinch') {
                  if (twoLastPinchDist > 10) {
                    const ratio = curDist / twoLastPinchDist;
                    if (ratio >= 1.12) {
                      twoLastPinchDist = curDist;
                      const pt = clientToNormalized(midX, midY);
                      if (pt) sendInput({ type: 'zoom', nx: pt.nx, ny: pt.ny, dir: 1 });
                    } else if (ratio <= 0.89) {
                      twoLastPinchDist = curDist;
                      const pt = clientToNormalized(midX, midY);
                      if (pt) sendInput({ type: 'zoom', nx: pt.nx, ny: pt.ny, dir: -1 });
                    }
                  }
                } else if (twoGesture === 'scroll') {
                  const dx = (midX - twoLastMidX) * 1.8;
                  const dy = (midY - twoLastMidY) * 1.8;
                  twoLastMidX = midX;
                  twoLastMidY = midY;
                  const pt = clientToNormalized(midX, midY);
                  if (pt && (Math.abs(dx) > 0.5 || Math.abs(dy) > 0.5)) {
                    sendInput({ type: 'scroll', nx: pt.nx, ny: pt.ny, dx: dx, dy: dy });
                  }
                }
              }
            }, { passive: false });

            stage.addEventListener('touchend', (e) => {
              if (e.target === fsBtn) return;
              e.preventDefault();
              const now = performance.now();
              if (touchMode === 'two' && e.touches.length === 0) {
                if (twoGesture === 'none' && (now - startTime) < 320) {
                  const pt = clientToNormalized(twoStartMidX, twoStartMidY);
                  if (pt) sendInput({ type: 'rightclick', nx: pt.nx, ny: pt.ny });
                }
                touchMode = 'none';
                twoGesture = 'none';
                return;
              }
              if (touchMode === 'drag' && e.touches.length === 0) {
                const t = e.changedTouches[0];
                const pt = clientToNormalized(t.clientX, t.clientY);
                if (pt) sendInput({ type: 'dragend', nx: pt.nx, ny: pt.ny });
                touchMode = 'none';
                return;
              }
              if (touchMode === 'one' && e.touches.length === 0) {
                const t = e.changedTouches[0];
                const dist = Math.hypot(t.clientX - startX, t.clientY - startY);
                if (dist <= 12 && (now - startTime) < 350) {
                  const pt = clientToNormalized(t.clientX, t.clientY);
                  if (pt) {
                    const isDouble = (now - lastTapTime) < 300 && Math.hypot(t.clientX - lastTapX, t.clientY - lastTapY) < 32;
                    if (isDouble) {
                      clearTimeout(singleTapTimer);
                      lastTapTime = 0;
                      sendInput({ type: 'dbltap', nx: pt.nx, ny: pt.ny });
                    } else {
                      lastTapTime = now;
                      lastTapX = t.clientX;
                      lastTapY = t.clientY;
                      singleTapTimer = setTimeout(() => {
                        sendInput({ type: 'tap', nx: pt.nx, ny: pt.ny });
                      }, 140);
                    }
                  }
                }
                touchMode = 'none';
              }
            }, { passive: false });

            stage.addEventListener('touchcancel', () => {
              touchMode = 'none';
            });

            function connectWS() {
              statusPill.textContent = 'Bağlanıyor...';
              statusPill.style.opacity = '1';
              ws = new WebSocket(wsUrl);
              ws.binaryType = 'blob';

              ws.onopen = () => {
                statusPill.textContent = 'Bağlandı';
                sendOrientation(true);
              };

              ws.onmessage = (event) => {
                if (event.data instanceof Blob && event.data.size > 0) {
                  renderBlob(event.data);
                }
              };

              ws.onclose = () => {
                statusPill.textContent = 'Yeniden bağlanıyor...';
                statusPill.style.opacity = '1';
                setTimeout(connectWS, 600);
              };

              ws.onerror = () => {
                try { ws.close(); } catch (e) {}
              };
            }

            connectWS();

            window.addEventListener('resize', () => sendOrientation(false));
            window.addEventListener('orientationchange', () => sendOrientation(false));
            if (window.screen && window.screen.orientation) {
              window.screen.orientation.addEventListener('change', () => sendOrientation(false));
            }

            function toggleFullScreen() {
              const target = stage;
              if (!document.fullscreenElement && !document.webkitFullscreenElement) {
                const req = target.requestFullscreen || target.webkitRequestFullscreen;
                if (req) {
                  Promise.resolve(req.call(target)).catch(() => {});
                }
                fsBtn.style.display = 'none';
              }
            }

            function onFsChange() {
              const isFs = !!(document.fullscreenElement || document.webkitFullscreenElement);
              fsBtn.style.display = isFs ? 'none' : 'block';
              // Reset any stuck decode flag across fullscreen compositor transition
              decoding = false;
              sendOrientation(false);
            }
            document.addEventListener('fullscreenchange', onFsChange);
            document.addEventListener('webkitfullscreenchange', onFsChange);
          </script>
        </body>
        </html>
        """
    }
}

final class WebSocketBroadcastServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.volkankoc.kocstream.ws", qos: .userInteractive)
    private var listener: NWListener?
    private var cancelSemaphore: DispatchSemaphore?
    private var clients: [ObjectIdentifier: NWConnection] = [:]
    private var videoInFlight: [ObjectIdentifier: Int] = [:]
    private let onClientCountChange: @Sendable (Int) -> Void
    private let onOrientationReport: @Sendable (Bool) -> Void
    private let onTouchInput: @Sendable (TouchInputEvent) -> Void

    init(
        onClientCountChange: @escaping @Sendable (Int) -> Void,
        onOrientationReport: @escaping @Sendable (Bool) -> Void,
        onTouchInput: @escaping @Sendable (TouchInputEvent) -> Void
    ) {
        self.onClientCountChange = onClientCountChange
        self.onOrientationReport = onOrientationReport
        self.onTouchInput = onTouchInput
    }

    var hasClients: Bool {
        queue.sync { !clients.isEmpty }
    }

    func start(port: Int, onError: @escaping @Sendable (String) -> Void) throws {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else {
            throw NSError(domain: "WSServer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Geçersiz WebSocket portu: \(port)"])
        }

        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        if let tcpOptions = parameters.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
            tcpOptions.noDelay = true
        }
        let wsOptions = NWProtocolWebSocket.Options()
        wsOptions.autoReplyPing = true
        parameters.defaultProtocolStack.applicationProtocols.insert(wsOptions, at: 0)

        let listener = try NWListener(using: parameters, on: nwPort)
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed(let error):
                onError("WebSocket sunucusu hatası (port \(port)): \(error.localizedDescription)")
                self?.cancelSemaphore?.signal()
            case .cancelled:
                self?.cancelSemaphore?.signal()
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.acceptClient(connection)
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    func stop() {
        var sem: DispatchSemaphore?
        queue.sync {
            for client in self.clients.values {
                client.cancel()
            }
            self.clients.removeAll()
            self.videoInFlight.removeAll()
            if let activeListener = self.listener {
                let s = DispatchSemaphore(value: 0)
                self.cancelSemaphore = s
                sem = s
                activeListener.cancel()
                self.listener = nil
            }
            self.onClientCountChange(0)
        }
        _ = sem?.wait(timeout: .now() + 1.0)
        queue.sync {
            self.cancelSemaphore = nil
        }
    }

    func broadcastVideoFrame(_ data: Data) {
        guard !data.isEmpty else { return }
        queue.async { [weak self] in
            guard let self, !self.clients.isEmpty else { return }
            let metadata = NWProtocolWebSocket.Metadata(opcode: .binary)
            let context = NWConnection.ContentContext(identifier: "jpeg", metadata: [metadata])
            for (id, client) in self.clients {
                let inflight = self.videoInFlight[id] ?? 0
                if inflight >= 2 {
                    continue
                }
                self.videoInFlight[id] = inflight + 1
                client.send(content: data, contentContext: context, isComplete: true, completion: .contentProcessed { [weak self] error in
                    guard let self else { return }
                    if let cur = self.videoInFlight[id] {
                        self.videoInFlight[id] = max(0, cur - 1)
                    }
                    if error != nil {
                        self.removeClient(id: id)
                    }
                })
            }
        }
    }

    private func acceptClient(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.clients[id] = connection
                self.videoInFlight[id] = 0
                self.onClientCountChange(self.clients.count)
                self.receiveLoop(connection, id: id)
            case .failed, .cancelled:
                self.removeClient(id: id)
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    private func receiveLoop(_ connection: NWConnection, id: ObjectIdentifier) {
        connection.receiveMessage { [weak self] data, context, _, error in
            guard let self else { return }
            if error != nil {
                self.removeClient(id: id)
                return
            }
            if let wsMeta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata {
                if wsMeta.opcode == .close {
                    self.removeClient(id: id)
                    return
                }
                if wsMeta.opcode == .text, let data,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let type = json["type"] as? String {
                    if type == "orientation", let portrait = json["portrait"] as? Bool {
                        self.onOrientationReport(portrait)
                    } else if let nx = json["nx"] as? Double, let ny = json["ny"] as? Double {
                        switch type {
                        case "tap":
                            self.onTouchInput(.tap(nx: nx, ny: ny))
                        case "dbltap":
                            self.onTouchInput(.doubleTap(nx: nx, ny: ny))
                        case "rightclick":
                            self.onTouchInput(.rightClick(nx: nx, ny: ny))
                        case "dragstart":
                            self.onTouchInput(.dragStart(nx: nx, ny: ny))
                        case "dragmove":
                            self.onTouchInput(.dragMove(nx: nx, ny: ny))
                        case "dragend":
                            self.onTouchInput(.dragEnd(nx: nx, ny: ny))
                        case "scroll":
                            let dx = json["dx"] as? Double ?? 0
                            let dy = json["dy"] as? Double ?? 0
                            self.onTouchInput(.scroll(nx: nx, ny: ny, dx: dx, dy: dy))
                        case "zoom":
                            let dir = json["dir"] as? Int ?? 1
                            self.onTouchInput(.zoom(nx: nx, ny: ny, direction: dir))
                        default:
                            break
                        }
                    }
                }
            }
            self.receiveLoop(connection, id: id)
        }
    }

    private func removeClient(id: ObjectIdentifier) {
        videoInFlight.removeValue(forKey: id)
        if let client = clients.removeValue(forKey: id) {
            client.cancel()
            onClientCountChange(clients.count)
        }
    }
}
