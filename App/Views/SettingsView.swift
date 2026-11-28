import SwiftUI
import MirrorCore

struct SettingsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Form {
            Section("About") {
                LabeledContent("Porthole", value: "Free and open source")
                Text("Apache License 2.0. Screen streaming for Android uses scrcpy by Genymobile. Ads may be added later; there is no paid license and the app never phones home to check one.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Android") {
                LabeledContent("adb", value: model.adb?.executable.path ?? "not found")
                LabeledContent("scrcpy server", value: model.serverJar?.lastPathComponent ?? "missing from app bundle")
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .padding()
    }
}
