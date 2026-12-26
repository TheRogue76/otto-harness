import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Controls to set and choose from, a list with identical rows and buttons that open file panels,
/// shown with `--controls`, for the harness's tests of `set-value`, `select`, `choose-file` and
/// `collect`.
struct ControlsView: View {
    static var isAsked: Bool { CommandLine.arguments.contains("--controls") }

    static let cities = ["Cupertino", "Sunnyvale", "San Jose", "Santa Clara", "Los Gatos"]
    static let groceries = (0..<60).map { ["Milk", "Bread", "Milk", "Eggs", "Milk", "Milk"][$0 % 6] }

    @State private var city = "Cupertino"
    @State private var size = "Small"
    @State private var sorted = "nothing"
    @State private var copies = 1
    @State private var level = 30.0
    @State private var zoom = 0.5
    @State private var agreed = false
    @State private var airplane = false
    @State private var color = "Red"
    @State private var chosen = "Nothing chosen"
    @State private var isAskingToDelete = false
    @State private var code = ""
    @State private var isCodeChecked = false

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            Form {
                LabeledContent("City") {
                    ComboBox(label: "City", options: Self.cities, text: $city).frame(width: 160)
                }
                Text("City is \(city)").accessibilityIdentifier("city-value")
                LabeledContent("Size") {
                    PopUp(label: "Size", options: ["Small", "Medium", "Large", "Huge"], disabled: ["Huge"], choice: $size).frame(width: 160)
                }
                Text("Size is \(size)").accessibilityIdentifier("size-value")
                Menu("Sort by") {
                    Button("Name") { sorted = "name" }
                    Button("Date") { sorted = "date" }
                }
                .accessibilityIdentifier("sort-menu")
                Text("Sorted by \(sorted)").accessibilityIdentifier("sort-value")
                Stepper("Copies: \(copies)", value: $copies, in: 1...5)
                    .accessibilityIdentifier("copies-stepper")
                Text("Copies are \(copies)").accessibilityIdentifier("copies-value")
                Slider(value: $level, in: 0...100, step: 10) { Text("Level") }
                    .accessibilityIdentifier("level-slider")
                Text("Level is \(Int(level))").accessibilityIdentifier("level-value")
                Slider(value: $zoom) { Text("Zoom") }
                    .accessibilityIdentifier("zoom-slider")
                Toggle("Agree", isOn: $agreed).toggleStyle(.checkbox)
                    .accessibilityIdentifier("agree-box")
                Toggle("Airplane mode", isOn: $airplane).toggleStyle(.switch)
                    .accessibilityIdentifier("airplane-switch")
                Picker("Color", selection: $color) {
                    ForEach(["Red", "Green", "Blue"], id: \.self) { Text($0) }
                }
                .pickerStyle(.radioGroup)
                Text("Color is \(color)").accessibilityIdentifier("color-value")
            }
            .frame(width: 340)
            VStack(alignment: .leading, spacing: 8) {
                Text("Groceries")
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(Self.groceries.enumerated()), id: \.offset) { _, name in
                            Text(name).frame(height: 24)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 180)
                .accessibilityIdentifier("groceries")
                Text("A short list")
                ScrollView {
                    VStack(alignment: .leading) {
                        Text("First")
                        Text("Second")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 70)
                .accessibilityIdentifier("short-list")
                Button("Choose File…") { choose(asSheet: true) }.accessibilityIdentifier("choose-file-button")
                Button("Choose in Window…") { choose(asSheet: false) }.accessibilityIdentifier("choose-window-button")
                Button("Choose Picture…") { choose(asSheet: true, types: [.png]) }.accessibilityIdentifier("choose-picture-button")
                Button("Choose Folder…") { choose(asSheet: true, folders: true) }.accessibilityIdentifier("choose-folder-button")
                Button("Save As…") { save() }.accessibilityIdentifier("save-button")
                Button("Delete Later…") { askToDeleteLater() }.accessibilityIdentifier("delete-button")
                HStack {
                    TextField("Code", text: $code).accessibilityIdentifier("code-field")
                    Button("Send Code") { chosen = "Sent \(code)" }.disabled(!isCodeChecked).accessibilityIdentifier("send-button")
                }
                .onChange(of: code) { checkLater() }
                Text(chosen).accessibilityIdentifier("chosen-value")
            }
            .frame(width: 300)
        }
        .padding(16)
        .frame(width: 720, height: 600)
        .sheet(isPresented: $isAskingToDelete) {
            VStack {
                Text("Delete it?")
                Button("Confirm") {
                    chosen = "Deleted"
                    isAskingToDelete = false
                }
                .accessibilityIdentifier("confirm-button")
            }
            .padding(24)
        }
    }

    /// Lets the code be sent 0.7 s after it changed, as an app does that checks it first, and says
    /// meanwhile that it is being checked.
    private func checkLater() {
        isCodeChecked = false
        chosen = "Checking \(code)"
        let asked = code
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            if asked == code { isCodeChecked = true }
        }
    }

    /// Asks whether to delete, 0.6 s later, as an app does that has something to look up first.
    private func askToDeleteLater() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { isAskingToDelete = true }
    }

    /// Opens an open panel, on the window or in one of its own.
    private func choose(asSheet: Bool, types: [UTType] = [], folders: Bool = false) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = folders
        panel.canChooseFiles = !folders
        if !types.isEmpty { panel.allowedContentTypes = types }
        show(panel, asSheet: asSheet) { "Chose \($0.lastPathComponent)" }
    }

    /// Opens a save panel on the window.
    private func save() {
        show(NSSavePanel(), asSheet: true) { "Would save \($0.lastPathComponent)" }
    }

    /// The folder the file panels start in: the one `--panel-folder=` gives, else the temporary one.
    private static var panelFolder: URL {
        let option = "--panel-folder="
        let given = CommandLine.arguments.first { $0.hasPrefix(option) }.map { String($0.dropFirst(option.count)) }
        return given.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? FileManager.default.temporaryDirectory
    }

    private func show(_ panel: NSSavePanel, asSheet: Bool, saying: @escaping (URL) -> String) {
        panel.directoryURL = Self.panelFolder
        let answer: (NSApplication.ModalResponse) -> Void = { response in
            chosen = response == .OK ? panel.url.map(saying) ?? "No file" : "Cancelled"
        }
        if asSheet, let window = NSApp.windows.first(where: { $0.title == "Harness Fixture" }) {
            panel.beginSheetModal(for: window, completionHandler: answer)
        } else {
            panel.begin(completionHandler: answer)
        }
    }
}

/// An `NSComboBox`.
struct ComboBox: NSViewRepresentable {
    let label: String
    let options: [String]
    @Binding var text: String

    func makeCoordinator() -> Delegate { Delegate(self) }

    func makeNSView(context: Context) -> NSComboBox {
        let box = NSComboBox()
        box.addItems(withObjectValues: options)
        box.stringValue = text
        box.delegate = context.coordinator
        box.setAccessibilityLabel(label)
        box.setAccessibilityIdentifier("city-box")
        return box
    }

    func updateNSView(_ box: NSComboBox, context: Context) {}

    /// Tells the binding what was chosen or typed.
    final class Delegate: NSObject, NSComboBoxDelegate {
        private let box: ComboBox

        init(_ box: ComboBox) { self.box = box }

        func comboBoxSelectionDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSComboBox, let value = view.objectValueOfSelectedItem as? String else { return }
            box.text = value
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let view = notification.object as? NSComboBox else { return }
            box.text = view.stringValue
        }
    }
}

/// An `NSPopUpButton`, some of whose items are disabled.
struct PopUp: NSViewRepresentable {
    let label: String
    let options: [String]
    let disabled: Set<String>
    @Binding var choice: String

    func makeCoordinator() -> Target { Target(self) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton()
        button.autoenablesItems = false
        for option in options {
            button.addItem(withTitle: option)
            button.lastItem?.isEnabled = !disabled.contains(option)
        }
        button.target = context.coordinator
        button.action = #selector(Target.choose)
        button.setAccessibilityLabel(label)
        button.setAccessibilityIdentifier("size-popup")
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {}

    /// Tells the binding what was chosen.
    @MainActor
    final class Target: NSObject {
        private let popUp: PopUp

        init(_ popUp: PopUp) { self.popUp = popUp }

        @objc func choose(_ sender: NSPopUpButton) {
            popUp.choice = sender.titleOfSelectedItem ?? ""
        }
    }
}
