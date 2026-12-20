import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var projects: [EditProject]
    @AppStorage("interfaceGender") private var gender: InterfaceGender = .female
    @AppStorage("autoInterface") private var autoInterface = true
    @State private var serverStatus: String = "Checking…"
    @State private var confirmClear = false
    @State private var doc: LegalDoc?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Pick Tools for Each Photo", isOn: $autoInterface)
                    Picker(autoInterface ? "Fallback Interface" : "Interface", selection: $gender) {
                        ForEach(InterfaceGender.allCases) { Text($0.rawValue).tag($0) }
                    }
                } header: { Text("Editor") } footer: {
                    Text("Facecard looks at the face in each photo and shows the matching tools, such as Makeup or Beards. You can always switch with ••• in the editor.")
                }
                Section("AI Tools") {
                    LabeledContent("Server", value: serverStatus)
                    Button("About cloud processing") { doc = .processing }
                }
                Section("Storage") {
                    LabeledContent("Projects", value: "\(projects.count)")
                    Button("Clear All Projects", role: .destructive) { confirmClear = true }
                        .disabled(projects.isEmpty)
                }
                Section("About") {
                    Button("Privacy Policy") { doc = .privacy }
                    Button("Terms of Use") { doc = .terms }
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .confirmationDialog("Delete all projects?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Delete \(projects.count) Projects", role: .destructive) { clearAll() }
            } message: { Text("Edits saved to your Photos library are not affected.") }
            .sheet(item: $doc) { LegalView(doc: $0) }
            .task {
                if let s = await AIClient().status() {
                    serverStatus = s.configured ? "Online" : "Not configured"
                } else {
                    serverStatus = "Unreachable"
                }
            }
        }
    }

    private func clearAll() {
        for p in projects {
            ImageStore.shared.delete(p.allFiles)
            context.delete(p)
        }
        try? context.save()
    }
}
