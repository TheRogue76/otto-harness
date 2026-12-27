import CGtk
import Foundation
import HarnessClient

/// The logos of the AI providers, as files that come with Otto.
enum ProviderLogo {
    /// Where a provider's logo is: in the share folder beside the program's, or in the checkout the program
    /// was built from.
    static func file(_ provider: AIProvider, program: String = ownProgram) -> String? {
        var folder = URL(fileURLWithPath: program).deletingLastPathComponent()
        while folder.path != "/" {
            for place in ["share/otto-harness/providers", "Resources/branding/providers"] {
                for ending in ["svg", "png"] {
                    let file = folder.appendingPathComponent("\(place)/\(provider.rawValue.lowercased()).\(ending)").path
                    if FileManager.default.fileExists(atPath: file) { return file }
                }
            }
            folder.deleteLastPathComponent()
        }
        return nil
    }

    private static let ownProgram = (try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe")) ?? CommandLine.arguments.first ?? ""

    /// The logo in its box; a sign for a server of the user's own, and the first letter where the file is
    /// missing.
    static func widget(_ provider: AIProvider) -> Widget {
        if provider == .local { return boxed(Gtk.icon("network-server-symbolic", size: 18)) }
        guard let path = file(provider) else { return boxed(Gtk.label(String(provider.name.prefix(1)), classes: ["tower-title"], xalign: 0.5)) }
        let logo = Gtk.picture(file: path, size: 20)
        if provider == .openAI { Gtk.style(logo, ["otto-ink"]) }
        return boxed(logo)
    }

    /// A small box with `sign` in its middle.
    static func boxed(_ sign: Widget) -> Widget {
        let box = Gtk.box(vertical: false, classes: ["otto-logo"])
        unsafe gtk_widget_set_hexpand(sign.pointer, 1)
        unsafe gtk_widget_set_halign(sign.pointer, GTK_ALIGN_CENTER)
        unsafe gtk_widget_set_hexpand(box.pointer, 0)
        unsafe gtk_widget_set_valign(box.pointer, GTK_ALIGN_CENTER)
        Gtk.append(box, sign)
        return box
    }
}
