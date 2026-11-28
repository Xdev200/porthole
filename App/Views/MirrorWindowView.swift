import SwiftUI
import MirrorCore
import MirrorApple

/// Looks up the device, then hosts the right platform view. Split in two so the @StateObject
/// controller is created once per window.
struct MirrorWindowView: View {
    let deviceID: String
    @EnvironmentObject var model: AppModel

    var body: some View {
        if let device = model.device(id: deviceID) {
            switch device.platform {
            case .android: AndroidMirrorView(device: device)
            case .iOS: IOSMirrorView(device: device)
            }
        } else {
            Text("Device disconnected").padding(40)
        }
    }
}

// MARK: - Android

private struct AndroidMirrorView: View {
    let device: MirrorDevice
    @EnvironmentObject var model: AppModel
    @StateObject private var controller = AndroidMirrorController()
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                VideoSurface(view: controller.view)
                    .aspectRatio(aspect, contentMode: .fit)
                statusOverlay
            }
            .background(.black)

            // Back / Home / Recents under the frame, like Beaming.
            HStack(spacing: 28) {
                Button { controller.pressBack() } label: { Image(systemName: "chevron.backward") }
                Button { controller.pressHome() } label: { Image(systemName: "circle") }
                Button { controller.pressRecents() } label: { Image(systemName: "square") }
                Spacer()
                Button { controller.rotate() } label: { Image(systemName: "rotate.right") }
                Button { controller.pressPower() } label: { Image(systemName: "power") }
            }
            .buttonStyle(.borderless)
            .padding(10)
            .disabled(controller.status != .live)
        }
        .onAppear { startMirroring() }
        .onDisappear { controller.stop() }
    }

    private var aspect: CGFloat {
        controller.videoSize.height > 0 ? controller.videoSize.width / controller.videoSize.height : 9.0 / 19.5
    }

    @ViewBuilder private var statusOverlay: some View {
        switch controller.status {
        case .connecting: ProgressView("Connecting…").colorScheme(.dark)
        case .stopped(let reason):
            VStack(spacing: 10) {
                Text(reason ?? "Stopped")
                    .foregroundStyle(.white).multilineTextAlignment(.center).padding(.horizontal)
                Button("Mirror Again") { startMirroring() }
            }
        default: EmptyView()
        }
    }

    private func startMirroring() {
        guard let adb = model.adb, let jar = model.serverJar else {
            return
        }
        controller.start(adb: adb, serial: device.id, serverJar: jar)
    }
}

// MARK: - iOS / iPadOS (view only)

private struct IOSMirrorView: View {
    let device: MirrorDevice
    @EnvironmentObject var model: AppModel
    @StateObject private var controller = IOSMirrorController()

    var body: some View {
        ZStack {
            VideoSurface(view: controller.view)
            if case .failed(let message) = controller.status {
                Text(message).foregroundStyle(.white).padding()
            }
        }
        .background(.black)
        .frame(minWidth: 240, minHeight: 400)
        .onAppear { controller.start(deviceID: device.id) }
        .onDisappear { controller.stop() }
    }
}

// MARK: - Shared bits

struct VideoSurface: NSViewRepresentable {
    let view: NSView
    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
