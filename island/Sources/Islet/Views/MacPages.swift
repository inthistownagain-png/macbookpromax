import AVFoundation
import SwiftUI
import IslandCore

struct BatteryPage: View {
    @ObservedObject var service: BatteryService
    var body: some View {
        if let r = service.reading {
            HStack(spacing: 24) {
                ZStack {
                    Ring(value: r.level, lineWidth: 9)
                    VStack(spacing: 2) {
                        if r.isPluggedIn { Image(systemName: "bolt.fill").font(.system(size: 13)) }
                        Text(Format.percent(r.level)).font(.system(size: 24, weight: .semibold))
                    }
                }
                .frame(width: 130, height: 130)
                VStack(alignment: .leading, spacing: 6) {
                    Text(r.isCharging ? "Charging" : r.isPluggedIn ? "Plugged in" : "On battery").font(.system(size: 16, weight: .semibold))
                    if let m = r.minutesLeft {
                        Text(r.isCharging ? "\(Format.minutes(m)) until full" : "\(Format.minutes(m)) left").font(.system(size: 13)).opacity(0.7)
                    }
                }
            }
        } else {
            EmptyPage(symbol: "powerplug", text: "This Mac has no battery.")
        }
    }
}

struct DevicesPage: View {
    @ObservedObject var service: DevicesService
    var body: some View {
        Group {
            if service.devices.isEmpty {
                EmptyPage(symbol: "headphones", text: "No Bluetooth devices are connected.")
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(service.devices) { device in
                            HStack(spacing: 12) {
                                Image(systemName: device.symbol).font(.system(size: 18)).frame(width: 28)
                                Text(device.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                Spacer()
                                ForEach(device.batteries.sorted { $0.key < $1.key }, id: \.key) { part, level in
                                    VStack(spacing: 1) {
                                        Text("\(level)%").font(.system(size: 12, weight: .semibold)).monospacedDigit()
                                        Text(part).font(.system(size: 10)).opacity(0.6)
                                    }
                                }
                            }
                            .padding(10)
                            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
            }
        }
        .onAppear { service.refresh() }
    }
}

struct UsagePage: View {
    @ObservedObject var service: UsageService
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                ForEach(AITool.allCases, id: \.self) { tool in
                    let totals = service.totals[tool] ?? UsageTotals()
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tool.rawValue).font(.system(size: 13, weight: .semibold))
                        Text(Format.count(totals.today)).font(.system(size: 28, weight: .light)).monospacedDigit()
                        Text("tokens today").font(.system(size: 11)).opacity(0.6)
                        Text("\(Format.count(totals.week)) in 7 days").font(.system(size: 12)).opacity(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            HStack(spacing: 6) {
                if service.isLoading { ProgressView().controlSize(.mini) }
                Text("Counted from logs on this Mac, cached tokens included.").font(.system(size: 11)).opacity(0.6)
            }
        }
        .frame(maxHeight: .infinity)
        .onAppear { service.refresh() }
    }
}

struct StatsPage: View {
    @ObservedObject var service: StatsService
    private let clock = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    var body: some View {
        let r = service.reading
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                gauge("CPU", r.cpu, Format.percent(r.cpu))
                gauge("Memory", r.memoryUsed / r.memoryTotal, Format.bytes(r.memoryUsed))
                gauge("Disk", 1 - r.diskFree / r.diskTotal, "\(Format.bytes(r.diskFree)) free")
                VStack(alignment: .leading, spacing: 4) {
                    Text("Network").font(.system(size: 11)).opacity(0.6)
                    Label("\(Format.bytes(r.down))/s", systemImage: "arrow.down")
                    Label("\(Format.bytes(r.up))/s", systemImage: "arrow.up")
                }
                .font(.system(size: 12)).monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
            }
            GeometryReader { g in
                Path { path in
                    let step = g.size.width / 59
                    let start = g.size.width - step * CGFloat(max(0, service.cpuHistory.count - 1))
                    for (i, v) in service.cpuHistory.enumerated() {
                        let point = CGPoint(x: start + step * CGFloat(i), y: g.size.height * (1 - v))
                        if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                }
                .stroke(.white.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
            .accessibilityLabel("CPU over the last two minutes")
        }
        .onAppear { service.refresh() }
        .onReceive(clock) { _ in service.refresh() }
    }

    private func gauge(_ name: String, _ value: Double, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.system(size: 11)).opacity(0.6)
            Text(text).font(.system(size: 14, weight: .semibold)).monospacedDigit().lineLimit(1)
            Bar(value: value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MirrorPage: View {
    @ObservedObject var service: MirrorService
    var body: some View {
        Group {
            if service.isRunning {
                CameraPreview(session: service.session).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                EmptyPage(symbol: "person.crop.square", text: service.problem ?? "Check how you look before a call. Nothing is recorded.",
                          button: "Start Camera") { service.start() }
            }
        }
        .onDisappear { service.stop() }
    }
}

private struct CameraPreview: NSViewRepresentable {
    var session: AVCaptureSession
    func makeNSView(context: Context) -> NSView {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        if let connection = layer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        let view = NSView()
        view.layer = layer
        view.wantsLayer = true
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

struct TerminalPage: View {
    @ObservedObject var service: TerminalService
    var body: some View {
        if service.isRunning {
            TerminalHost(view: service.view)
        } else {
            EmptyPage(symbol: "terminal", text: "A shell in your home folder. It keeps running while the island is closed.",
                      button: "Start Terminal") { service.start() }
        }
    }
}

/// Moves the one terminal view in and out of the page, so the session survives.
private struct TerminalHost: NSViewRepresentable {
    var view: NSView
    func makeNSView(context: Context) -> NSView {
        let host = NSView()
        view.removeFromSuperview()
        view.frame = host.bounds
        view.autoresizingMask = [.width, .height]
        host.addSubview(view)
        return host
    }
    func updateNSView(_ host: NSView, context: Context) {}
}
