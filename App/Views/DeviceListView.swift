import SwiftUI
import MirrorCore

struct DeviceListView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            if model.adbMissing { adbBanner }
            if model.devices.isEmpty {
                emptyState
            } else {
                List(model.devices) { device in
                    DeviceRow(device: device,
                              onMirror: { openWindow(id: "mirror", value: device.id) },
                              onWifi: { switchToWifi(device) })
                }
            }
            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(.red).padding(8)
            }
        }
        .navigationTitle("Porthole")
    }

    private var adbBanner: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text("adb not found. Run `brew install android-platform-tools`, then relaunch to see Android devices.")
                .font(.callout)
            Spacer()
        }
        .padding(10)
        .background(.yellow.opacity(0.15))
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "cable.connector").font(.system(size: 40)).foregroundStyle(.secondary)
            Text("Plug in a device").font(.title3.weight(.semibold))
            Text("iPhone or iPad: connect by USB and tap Trust.\nAndroid: enable USB debugging, connect, and allow this Mac.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private func switchToWifi(_ device: MirrorDevice) {
        Task {
            do { try await model.switchToWifi(device); errorMessage = nil }
            catch { errorMessage = error.localizedDescription }
        }
    }
}

struct DeviceRow: View {
    let device: MirrorDevice
    let onMirror: () -> Void
    let onWifi: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: device.platform == .android ? "smartphone" : "iphone")
                .font(.title2)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name).font(.headline)
                HStack(spacing: 6) {
                    tag(device.connection == .usb ? "USB" : "Wi-Fi")
                    tag(device.supportsControl ? "Control" : "View only")
                    if device.state != .ready { tag(stateText, color: .orange) }
                }
            }
            Spacer()
            if device.platform == .android, device.connection == .usb, device.isMirrorable {
                Button("Go wireless", action: onWifi).buttonStyle(.link)
            }
            Button("Mirror", action: onMirror)
                .buttonStyle(.borderedProminent)
                .disabled(!device.isMirrorable)
        }
        .padding(.vertical, 4)
    }

    private var stateText: String {
        switch device.state {
        case .unauthorized: return "Allow USB debugging on the phone"
        case .offline: return "Offline"
        default: return "Not ready"
        }
    }

    private func tag(_ text: String, color: Color = .secondary) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}
