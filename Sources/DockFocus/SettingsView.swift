import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text("DockFocus").font(.title2.bold())
                    HStack(spacing: 6) {
                        Circle().fill(model.monitoring ? Color.green : Color.secondary).frame(width: 7, height: 7)
                        Text(model.statusTitle)
                        Text("·")
                        Text(String(format: localized("Displays: %d"), model.displayCount))
                    }.foregroundStyle(.secondary)
                }
                Spacer()
            }.padding(.horizontal, 22).padding(.top, 14)

            Form {
                Section {
                    Toggle("Launch at login", isOn: Binding(
                        get: { model.login == .enabled || model.login == .requiresApproval },
                        set: model.setLogin
                    ))
                    if model.login == .requiresApproval {
                        Button("Approve in Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                    LabeledContent("Accessibility") {
                        if model.trusted {
                            Label("Granted", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Button("Open System Settings…") { model.requestAccess() }
                        }
                    }
                } footer: {
                    if !model.trusted {
                        Text("Allow DockFocus to control windows in Privacy & Security → Accessibility. Focus changes are disabled until access is granted.")
                    }
                }

                Section {
                    if model.exclusions.isEmpty {
                        Text("No excluded applications").foregroundStyle(.secondary)
                    } else {
                        ForEach(model.exclusions.keys.sorted(), id: \.self) { id in
                            HStack {
                                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                        .resizable().frame(width: 22, height: 22)
                                }
                                Text(model.exclusions[id] ?? id).lineLimit(1).help(id)
                                Spacer()
                                Button { model.removeExclusion(id) } label: {
                                    Image(systemName: "minus.circle").foregroundStyle(.secondary)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(Text(localized("Remove") + " " + (model.exclusions[id] ?? id)))
                            }
                        }
                    }
                    Button(action: model.addExclusions) {
                        Label("Add Applications…", systemImage: "plus")
                    }
                } header: {
                    Text("Exclusions")
                } footer: {
                    Text("DockFocus leaves window focus unchanged for these applications.")
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 490, height: 458)
        .alert("DockFocus", isPresented: Binding(get: { model.errorMessage != nil },
                                                set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }
}
