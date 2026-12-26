import Foundation
import HarnessCore

/// A file dialog as accessibility shows it, and what in it answers it.
struct FileDialogTree: Sendable {
    /// One element of a dialog that is showing.
    struct Node: Equatable, Sendable {
        var path: String
        var parent: String
        var role: UInt32
        var name: String
        var identifier: String
        var states: ATSPIStates
        /// Its action names, as the toolkit writes them.
        var actions: [String]
        var isEditable: Bool
        /// Whether another element labels it.
        var isLabelled = false
    }

    /// The toolkits' dialogs, which each take a path in their own way.
    enum Kind: Equatable, Sendable {
        /// GTK 3's, also the one xdg-desktop-portal-gtk shows: an action brings up its path field.
        case gtk3
        /// The one GTK 4 shows in the app itself: its path field comes up only with a key.
        case gtk4
        /// GNOME's Files, for GNOME's portal: its path field shows the folder, and goes to one only
        /// with a key.
        case nautilus
        /// KDE's and Qt's own: the name field takes a whole path.
        case qt
    }

    var kind: Kind
    /// The dialog and everything showing in it, each after its parent.
    var nodes: [Node]

    /// The dialog whose nodes these are, window first; nil when they aren't those of one.
    init?(_ nodes: [Node]) {
        guard let kind = nodes.first.flatMap({ Self.kind(role: $0.role, identifier: $0.identifier) }) else { return nil }
        self.kind = kind
        self.nodes = nodes
    }

    /// Which dialog a window with this role and identifier is; nil for any other window.
    static func kind(role: UInt32, identifier: String) -> Kind? {
        if identifier == "NautilusFileChooser" { return .nautilus }
        if identifier == "GtkFileChooserDialog" { return .gtk4 }
        if identifier.split(separator: ".").last.map({ $0.hasSuffix("FileDialog") || $0 == "KDirSelectDialog" }) == true { return .qt }
        return role == 19 ? .gtk3 : nil
    }

    func node(identifier: String) -> Node? { nodes.first { $0.identifier == identifier } }

    func children(of path: String) -> [Node] { nodes.filter { $0.parent == path } }

    func below(_ path: String) -> [Node] {
        var inside: Set<String> = [path]
        return nodes.filter { node in
            guard node.path != path, inside.contains(node.parent) else { return false }
            inside.insert(node.path)
            return true
        }
    }

    /// Whether it asks where to save: it shows a field for the file's name, which one that opens
    /// files has only in Qt, where saving adds a checkbox for the name's extension.
    var isSave: Bool {
        switch kind {
        case .gtk3: nodes.contains { $0.isEditable && $0.isLabelled }
        case .gtk4: nodes.contains { $0.isEditable }
        case .nautilus: node(identifier: "filename_entry") != nil
        case .qt: nodes.contains { $0.role == 7 && $0.identifier.hasSuffix("KFileWidget.QSplitter.QWidget.QCheckBox") }
        }
    }

    /// The field that takes a path: GTK 3's once it was brought up, or Qt's for the name.
    var pathField: Node? {
        switch kind {
        case .gtk3: nodes.first { $0.isEditable && !$0.isLabelled }
        case .gtk4: nil
        case .nautilus: node(identifier: "location_entry")
        case .qt: nodes.first { node in
            node.isEditable && ["KUrlComboBox", "KDirSelectDialog"].contains(where: node.identifier.contains) || node.identifier.hasSuffix("fileNameEdit")
        }
        }
    }

    /// Whether it is KDE's dialog for choosing a folder, which takes nothing else.
    var takesOnlyFolders: Bool { nodes[0].identifier.hasSuffix("KDirSelectDialog") }

    /// The buttons that can be pressed now.
    var pressableButtons: Set<String> {
        Set(nodes.filter { $0.role == 43 && $0.states.contains(.sensitive) }.map(\.path))
    }

    /// The button that accepts what a Qt dialog's name field holds: the only one with a name that
    /// came to be pressable since `before`, when the field was empty, or else the only one called
    /// what Qt calls it.
    func acceptButton(before: Set<String>) -> Node? {
        let pressable = nodes.filter { $0.role == 43 && $0.states.contains(.sensitive) && !$0.name.isEmpty }
        let new = pressable.filter { !before.contains($0.path) }
        if new.count == 1 { return new[0] }
        let named = pressable.filter { ["open", "select", "choose", "ok"].contains($0.name.replacingOccurrences(of: "&", with: "").lowercased()) }
        return new.isEmpty && named.count == 1 ? named[0] : nil
    }

    /// The table of files of GTK 3's dialog.
    var fileTable: Node? { kind == .gtk3 ? nodes.first { $0.role == 55 } : nil }

    /// Whether the list shows the file or folder called `name` as one that can't be chosen.
    func showsDisabled(_ name: String) -> Bool {
        let items = items(called: name)
        return !items.isEmpty && items.allSatisfy { !$0.states.contains(.sensitive) && !$0.states.contains(.enabled) }
    }

    /// The folder GTK 3's path bar shows, whose buttons go from the innermost out; nil when it can't
    /// be told.
    func pathBarFolder(home: String) -> String? {
        guard let layer = nodes.first(where: { $0.role == 62 && $0.states.contains(.checked) }) else { return nil }
        let folders = children(of: layer.parent).filter { $0.role == 62 }
        guard let shown = folders.firstIndex(of: layer) else { return nil }
        return Self.folder(folders[shown...].map(\.name).reversed(), home: home)
    }

    /// The folders of GTK 4's path bar from the outermost, and which of them it shows.
    var pathBar: (folders: [Node], shown: Int)? {
        guard let header = node(identifier: "browse_header_stack"),
              let shown = below(header.path).first(where: { $0.role == 62 && $0.states.contains(.pressed) }) else { return nil }
        let folders = children(of: shown.parent).filter { $0.role == 62 }
        return folders.firstIndex(of: shown).map { (folders, $0) }
    }

    /// The list of files, whose selection can be set: GTK 4's rows or Files' cells.
    var fileList: Node? {
        switch kind {
        case .gtk4: nodes.first { $0.role == 31 && $0.actions.contains("list.select-all") } ?? nodes.first { $0.role == 55 && $0.actions.contains("list.select-all") }
        case .nautilus: nodes.first { [31, 55].contains($0.role) && $0.actions.contains("list.select-all") }
        case .gtk3, .qt: nil
        }
    }

    /// The items of the list that are the file or folder called `name`: Files names an item after
    /// it and its kind, GTK 4 a row after all its columns, the first of which is the name.
    func items(called name: String) -> [Node] {
        guard let list = fileList else { return [] }
        return children(of: list.path).filter { item in
            if kind == .nautilus { return Self.isFilesName(item.name, of: name) }
            return item.name == name || children(of: item.path).first?.name == name
        }
    }

    /// How many items the list has built.
    var itemCount: Int { fileList.map { children(of: $0.path).count } ?? 0 }

    /// Whether `label`, as Files names an item (`letter.txt. File`), is that of `name`.
    static func isFilesName(_ label: String, of name: String) -> Bool {
        guard label.hasPrefix(name + ". ") else { return false }
        return !label.dropFirst(name.count + 2).contains(". ")
    }

    /// The folder GTK 4's path bar stands for: a full path when it starts at `/`, or at the user's
    /// home folder, by its name; nil when it starts elsewhere, as one cut off does.
    static func folder(_ names: [String], home: String) -> String? {
        guard let first = names.first else { return nil }
        if first == "/" { return "/" + names.dropFirst().joined(separator: "/") }
        guard !home.isEmpty, first == (home as NSString).lastPathComponent else { return nil }
        return ([home] + names.dropFirst()).joined(separator: "/")
    }

    /// Whether `folder` is `other` or a folder above it.
    static func isAbove(_ folder: String, _ other: String) -> Bool {
        folder == other || folder == "/" || other.hasPrefix(folder + "/")
    }
}
