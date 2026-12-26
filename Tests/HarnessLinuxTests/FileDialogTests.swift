import Foundation
import Synchronization
import Testing
@testable import HarnessLinux

struct FileDialogTests {
    private func node(
        _ path: String, in parent: String, role: UInt32 = 39, name: String = "", id: String = "", actions: [String] = [],
        editable: Bool = false, labelled: Bool = false, _ states: ATSPIState...
    ) -> FileDialogTree.Node {
        FileDialogTree.Node(
            path: path, parent: parent, role: role, name: name, identifier: id, states: ATSPIStates(bits: states.reduce(0) { $0 | 1 << $1.rawValue }),
            actions: actions, isEditable: editable, isLabelled: labelled
        )
    }

    @Test(arguments: [
        (19, "", FileDialogTree.Kind.gtk3), (16, "GtkFileChooserDialog", .gtk4), (23, "NautilusFileChooser", .nautilus),
        (16, "QApplication.FileDialog", .qt), (16, "QApplication.QFileDialog", .qt), (16, "QApplication.KDirSelectDialog", .qt), (16, "QApplication.QMessageBox", nil), (23, "", nil),
    ] as [(UInt32, String, FileDialogTree.Kind?)])
    func tellsFileDialogsFromOtherWindows(role: UInt32, identifier: String, kind: FileDialogTree.Kind?) {
        #expect(FileDialogTree.kind(role: role, identifier: identifier) == kind)
    }

    @Test func tellsADialogThatSavesFromOneThatOpens() throws {
        let gtk3 = node("/w", in: "", role: 19)
        #expect(try #require(FileDialogTree([gtk3, node("/f", in: "/w", role: 61, editable: true, labelled: true)])).isSave)
        let opening = try #require(FileDialogTree([gtk3, node("/f", in: "/w", role: 61, editable: true)]))
        #expect(!opening.isSave && opening.pathField?.path == "/f")
        let gtk4 = node("/w", in: "", role: 16, id: "GtkFileChooserDialog")
        #expect(try #require(FileDialogTree([gtk4, node("/f", in: "/w", role: 61, editable: true)])).isSave)
        #expect(try !#require(FileDialogTree([gtk4])).isSave)
        let files = node("/w", in: "", role: 23, id: "NautilusFileChooser")
        #expect(try #require(FileDialogTree([files, node("/f", in: "/w", role: 61, id: "filename_entry", editable: true)])).isSave)
        let kde = node("/w", in: "", role: 16, id: "QApplication.FileDialog")
        let name = node("/n", in: "/w", role: 61, id: "QApplication.FileDialog.KFileWidget.QSplitter.QWidget.KUrlComboBox.KLineEdit", editable: true)
        let box = node("/c", in: "/w", role: 7, id: "QApplication.FileDialog.KFileWidget.QSplitter.QWidget.QCheckBox")
        #expect(try #require(FileDialogTree([kde, name, box])).isSave)
        let open = try #require(FileDialogTree([kde, name]))
        #expect(!open.isSave && open.pathField?.path == "/n")
    }

    @Test func findsTheButtonThatAcceptsAQtDialogsPath() throws {
        let kde = node("/w", in: "", role: 16, id: "QApplication.FileDialog")
        let close = node("/c", in: "/w", role: 43, name: "Abbrechen", .sensitive)
        let open = node("/o", in: "/w", role: 43, name: "&Öffnen", .sensitive)
        let icon = node("/i", in: "/w", role: 43, .sensitive)
        let filled = try #require(FileDialogTree([kde, close, open, icon]))
        #expect(filled.acceptButton(before: ["/c"])?.path == "/o" && filled.acceptButton(before: ["/c", "/o", "/i"]) == nil)
        let select = node("/s", in: "/w", role: 43, name: "&Select", .sensitive)
        let folders = try #require(FileDialogTree([node("/w", in: "", role: 16, id: "QApplication.KDirSelectDialog"), close, select]))
        #expect(folders.takesOnlyFolders && folders.acceptButton(before: folders.pressableButtons)?.path == "/s")
        #expect(folders.acceptButton(before: []) == nil && !filled.takesOnlyFolders)
    }

    @Test func seesAFileThatCannotBeChosen() throws {
        func dialog(_ state: ATSPIState) throws -> FileDialogTree {
            try #require(FileDialogTree([
                node("/w", in: "", role: 16, id: "GtkFileChooserDialog"), node("/l", in: "/w", role: 31, actions: ["list.select-all"]),
                node("/a", in: "/l", role: 90, name: "a.txt", state),
            ]))
        }
        #expect(try dialog(.showing).showsDisabled("a.txt") && !dialog(.sensitive).showsDisabled("a.txt") && !dialog(.showing).showsDisabled("b.txt"))
    }

    @Test func readsTheFolderOfGTK3sPathBar() throws {
        let dialog = try #require(FileDialogTree([
            node("/w", in: "", role: 19), node("/new", in: "/w", role: 62, name: "Create Folder"), node("/bar", in: "/w"),
            node("/0", in: "/bar", role: 62, name: "deeper"), node("/1", in: "/bar", role: 62, name: "files", .checked), node("/2", in: "/bar", role: 62, name: "ada"),
        ]))
        #expect(dialog.pathBarFolder(home: "/home/ada") == "/home/ada/files" && dialog.pathBarFolder(home: "/home/bob") == nil)
    }

    @Test func readsTheFolderOfAPathBar() throws {
        let dialog = try #require(FileDialogTree([
            node("/w", in: "", role: 16, id: "GtkFileChooserDialog"), node("/h", in: "/w", id: "browse_header_stack"),
            node("/new", in: "/h"), node("/create", in: "/new", role: 62, name: "Create Folder"), node("/bar", in: "/h"),
            node("/1", in: "/bar", role: 62, name: "home"), node("/2", in: "/bar", role: 62, name: "files", .pressed),
            node("/3", in: "/bar", role: 62, name: "deeper"),
        ]))
        let bar = try #require(dialog.pathBar)
        #expect(bar.folders.map(\.name) == ["home", "files", "deeper"] && bar.shown == 1)
    }

    @Test func aPathBarStandsForAFolderOnlyWhenItsStartIsKnown() {
        #expect(FileDialogTree.folder(["/", "usr", "share"], home: "/home/ada") == "/usr/share")
        #expect(FileDialogTree.folder(["/"], home: "/home/ada") == "/")
        #expect(FileDialogTree.folder(["ada", "Documents"], home: "/home/ada") == "/home/ada/Documents")
        #expect(FileDialogTree.folder(["Documents", "Letters"], home: "/home/ada") == nil)
        #expect(FileDialogTree.folder([], home: "/home/ada") == nil && FileDialogTree.folder(["Recent"], home: "") == nil)
        #expect(FileDialogTree.isAbove("/home", "/home/ada") && FileDialogTree.isAbove("/", "/a") && !FileDialogTree.isAbove("/ho", "/home"))
    }

    @Test func findsAFileByItsWholeName() throws {
        #expect(FileDialogTree.isFilesName("my letter.txt. File", of: "my letter.txt"))
        #expect(!FileDialogTree.isFilesName("my letter.txt. File", of: "my letter"))
        #expect(!FileDialogTree.isFilesName("a. b. Folder", of: "a"))
        let gtk = try #require(FileDialogTree([
            node("/w", in: "", role: 16, id: "GtkFileChooserDialog"), node("/l", in: "/w", role: 31, actions: ["list.select-all"]),
            node("/a", in: "/l", role: 90, name: "a.txt 2 bytes Text"), node("/a/n", in: "/a", role: 56, name: "a.txt"),
            node("/b", in: "/l", role: 90, name: "a.txt 2 2 bytes Text"), node("/b/n", in: "/b", role: 56, name: "a.txt 2"),
        ]))
        #expect(gtk.items(called: "a.txt").map(\.path) == ["/a"] && gtk.items(called: "a.txt 2").map(\.path) == ["/b"] && gtk.itemCount == 2)
    }

    @Test(arguments: [0, 1, 40, 250, 402])
    func seeksARowAmongTheOnesATableKeeps(goal: Int) async {
        let kept = goal == 0 ? Array(0..<200) : [0] + Array(max(1, goal - 100)..<min(403, goal + 100))
        let asked = Mutex(0)
        let found = await FileDialog.seek(goal) { place in
            asked.withLock { $0 += 1 }
            guard place < kept.count else { return .none }
            return place % 3 == 1 && kept[place] != goal ? .unnamed : .item(kept[place])
        }
        #expect(found && asked.withLock { $0 } <= kept.count)
        #expect(await !FileDialog.seek(999) { $0 < 50 ? .item($0) : .none })
    }

    @Test func readsWhoAskedAPortal() {
        #expect(PortalRequests.busName("1_42") == ":1.42")
        let node = "<node><interface name=\"org.freedesktop.DBus.Peer\"/><node name=\"1_42\"/><node name=\"1_7\"/></node>"
        #expect(PortalRequests.childNames(in: node) == ["1_42", "1_7"] && PortalRequests.childNames(in: "<node/>").isEmpty)
    }

    @Test func aPathMustBeWholeAndExist() throws {
        #expect(throws: (any Error).self) { try LinuxDesktop.file(at: "letter.txt") }
        #expect(throws: (any Error).self) { try LinuxDesktop.file(at: "/no/such/letter.txt") }
        #expect(try LinuxDesktop.file(at: " /tmp ").path == "/tmp")
        #expect(try LinuxDesktop.file(at: "~").path == NSHomeDirectory())
    }

    @Test func readsAProcesssVariables() {
        #expect(LinuxProcesses().environment(of: getpid())["PATH"] == ProcessInfo.processInfo.environment["PATH"])
        #expect(LinuxProcesses.contents(of: "/no/such/file").isEmpty)
    }
}
