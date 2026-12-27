import Foundation
import HarnessProtocol

extension Lines {
    /// One line of the command list: a command's form and what it does; `pictures` when it is one
    /// of the lines about pictures.
    struct CommandHelp {
        var form: String
        var meaning: String
        var pictures = false

        /// The line as the list shows it.
        var line: String {
            form.padding(toLength: max(form.count, 17), withPad: " ", startingAt: 0) + " " + meaning
        }
    }

    /// Everything said of one command: its lines in the list, what `help` says beyond them, and
    /// examples.
    struct Verb {
        var word: String
        var forms: [CommandHelp]
        var detail: String
        var examples: [String]

        /// What `help` answers for the command, with the lines about pictures when `pictures`.
        func help(pictures: Bool) -> String {
            let lines = forms.filter { pictures || !$0.pictures }.map { "\($0.form): \($0.meaning)" }
            return (lines + [detail, "example: " + examples.joined(separator: ", or ")]).joined(separator: " | ")
        }
    }

    /// Every command, in the order it is listed: the one place its wording is kept, for the list
    /// that `do`'s description gives, for `help`, and for the words there are.
    static let verbs: [Verb] = [
        Verb(
            word: "look",
            forms: [
                CommandHelp(form: "look", meaning: #"list the window, each element as: ref role "label" state"#),
                CommandHelp(form: "look <el>", meaning: "list only what is inside one element"),
            ],
            detail: "A listing holds what is in view, at most \(listingLimit) elements; find reaches the rest.",
            examples: [#"look "Sidebar""#]
        ),
        Verb(
            word: "find",
            forms: [CommandHelp(form: "find <text>", meaning: "elements whose label or value holds the text, in view or not")],
            detail: "It also takes a role and a label, or an identifier, and gives the first \(findLimit); one marked out of view can still be pressed, and scroll-to brings it into view. find ocr <text> reads the window's pixels, for text that isn't an element, and answers with points to click.",
            examples: ["find Total", #"find button "Delete""#, "find ocr Total"]
        ),
        Verb(
            word: "see",
            forms: [CommandHelp(form: "see [<el>]", meaning: "a picture of the window, or of one element", pictures: true)],
            detail: "A point in a later line is a pixel of the last picture of its window, or of its app when the call names no window. With no picture yet a point is refused.",
            examples: [#"see "Chart""#]
        ),
        Verb(
            word: "read",
            forms: [
                CommandHelp(form: "read <el>", meaning: "all the text of an element, a list or table to its end; until <text> or max <n> reads part of one, and more goes on from there"),
                CommandHelp(form: "read page", meaning: "the text of the web page"),
            ],
            detail: "On a list or table, until <text> stops after the first item that holds the text and max <n> after n items; either reads from the top and says so when it couldn't. A plain read scrolls a list when the app shows that it holds more, which a web page that loads more as it scrolls doesn't: give max 500 there. read <el> more carries on after the last item the last read of it gave, with until or max if you like. read page takes all three too, for the longest list on the page. read every <el> reads each element that matches, scrolling the window for more of them; <el> may then be a role alone, like row or article.",
            examples: [#"read "Orders" until "March 3" max 200"#, #"read "Orders" more"#, #"read every button "Item ""#]
        ),
        Verb(
            word: "wait",
            forms: [CommandHelp(form: "wait [gone] <text>", meaning: "until the text shows, or goes; wait <seconds> pauses; wait alone, until the window is still")],
            detail: "A wait for a text gives up after 10 seconds, or after within <seconds> at the end. In place of a text it takes a ref, a role and a label, or an identifier; a text that looks like one of those, or is a number, goes in double quotes. A pause is at most 30 seconds. wait ocr <text> waits for a text in the window's pixels, for text that isn't an element, and answers with a point to click.",
            examples: [#"wait gone "Loading" within 60"#, "wait ocr Total"]
        ),
        Verb(
            word: "expect",
            forms: [CommandHelp(form: "expect <el> <state>", meaning: #"fail unless it is on, off, enabled, disabled, focused, selected, visible, gone, or shows "text"; with no state, unless it is there"#)],
            detail: #"It keeps checking for 5 seconds, or within <seconds> at the end. Also not focused, not selected, not visible, and count <n> for how many elements match. The text is the whole value, or the label of an element with none; holds "text" asks for a part of either. <el> may be a role alone, like link, or ocr "text" for a text in the window's pixels. expect items <n>, expect first item "text" and expect last item "text" check the list the last read gave."#,
            examples: [#"expect "Total" "42" within 10"#, #"expect #status holds "Saved""#, #"expect last item "Order 40""#]
        ),
        Verb(
            word: "press",
            forms: [CommandHelp(form: "press <el>", meaning: "press a button, link, tab or other control")],
            detail: "It works in the background; an element that can't be pressed is clicked.",
            examples: [#"press button "Save""#]
        ),
        Verb(
            word: "select",
            forms: [
                CommandHelp(form: "select <el>", meaning: "select a row or item, such as a file in a list by its name"),
                CommandHelp(form: "select <el> <option>", meaning: "choose an option by its name in a pop-up, menu button or combo box"),
            ],
            detail: "It opens the menu, presses the option and closes the menu again, in the background; an option that isn't there is refused with the ones that are.",
            examples: [#"select "notes.txt""#, #"select "Size" Large"#]
        ),
        Verb(
            word: "set",
            forms: [CommandHelp(form: "set <el> <value>", meaning: "replace a field's text, or set a switch or checkbox (on, off), slider, stepper or pop-up")],
            detail: #"The value runs to the end of the line; in double quotes it may hold \n, \t, \" and \\, and "" empties a field. A slider or stepper takes a number on the scale the listing shows (0 to 1 on iOS), goes to the nearest value it has, and the reply says which. A field that nothing else took may want key tab. An address put in a browser's address bar loads with key return. A text with headings, lists, links, tables or images is refused, as a value would flatten it: select what to replace, then type or paste."#,
            examples: [#"set "Name" Ada"#, #"set "Wi-Fi" on"#]
        ),
        Verb(
            word: "focus",
            forms: [CommandHelp(form: "focus <el>", meaning: "put the keyboard focus there")],
            detail: "type, paste and key then go to it.",
            examples: [#"focus "Search""#]
        ),
        Verb(
            word: "type",
            forms: [CommandHelp(form: "type <text>", meaning: "type at the keyboard focus")],
            detail: #"The text runs to the end of the line; in double quotes it may hold \n, \t, \" and \\. type real "<text>", with the quotes, brings the app to the front and uses the real keyboard, for an app that ignores the other."#,
            examples: ["type hello", #"type real "hello""#]
        ),
        Verb(
            word: "key",
            forms: [CommandHelp(form: "key <keys>", meaning: "send a key or shortcut: return, tab, escape, \(exampleShortcut)")],
            detail: "Also space, delete, home, end, pageup, pagedown, up, down, left, right and f1 to f12, with cmd, shift, opt and ctrl joined by +. key real <keys> brings the app to the front and uses the real keyboard, for an app that ignores the other.",
            examples: ["key \(exampleShortcut)", "key real down"]
        ),
        Verb(
            word: "paste",
            forms: [CommandHelp(form: "paste <text>", meaning: "paste at the keyboard focus; the clipboard is put back")],
            detail: "Faster than type for a long text, and written the same way.",
            examples: [#"paste "first line\nsecond line""#]
        ),
        Verb(
            word: "choose-file",
            forms: [CommandHelp(form: "choose-file <path>", meaning: "answer the open file dialog with a file or folder")],
            detail: "Press the button that opens the dialog first. The path is whole, starting with / or ~, and runs to the end of the line. It works in the background; a dialog that ignores that gets the real keyboard. It doesn't answer dialogs for saving.",
            examples: ["choose-file ~/Pictures/photo.png"]
        ),
        Verb(
            word: "scroll-to",
            forms: [CommandHelp(form: "scroll-to <el>", meaning: "bring it into view")],
            detail: "It scrolls whatever holds the element, in the background where the window takes that, else with the user's own mouse.",
            examples: [#"scroll-to "Privacy""#]
        ),
        Verb(
            word: "point",
            forms: [CommandHelp(form: "point <el> [<note>]", meaning: "show the user where it is, with a note; it presses nothing")],
            detail: "It scrolls the element into view and draws a ring around it with the note beside it, for a few seconds. Nothing may cover it, so activate its window first if something does. Not on a simulator or an Android device, nor above a full screen window in KDE or Sway.",
            examples: [#"point "Export" "It's this button""#]
        ),
        Verb(
            word: "click",
            forms: [
                CommandHelp(
                    form: "click <el>",
                    meaning: "click it with the mouse when press can't reach it; click twice <el>; click right <el> opens a menu whose items come back to press"
                ),
                CommandHelp(form: "click <x>,<y>", meaning: "click a point as it is in the last picture; the lines below take one too", pictures: true),
            ],
            detail: "It clicks in the background where the window takes that; a text field or a sheet doesn't, and gets the user's own mouse, as click real always does. To write in a field, set or focus it. cmd, shift, opt or ctrl before the element is held down, and the words combine. ocr \"text\" in place of the element clicks a text in the window's pixels.",
            examples: [#"click real right "Report""#, #"click cmd "Row 2""#]
        ),
        Verb(
            word: "hover",
            forms: [CommandHelp(form: "hover <el>", meaning: "hold the mouse over it")],
            detail: "It uses the user's own mouse, for 1.2 seconds or as many as follow the element, and says what showed meanwhile. A point x,y works too.",
            examples: [#"hover "Help" 3"#]
        ),
        Verb(
            word: "long-press",
            forms: [CommandHelp(form: "long-press <el>", meaning: "press and hold")],
            detail: "It holds for 1 second or as many as follow the element. A point x,y works too.",
            examples: [#"long-press "Photo" 2"#]
        ),
        Verb(
            word: "scroll",
            forms: [CommandHelp(form: "scroll <el> <dir>", meaning: "scroll over it: up, down, left or right")],
            detail: "It goes \(Int(scrollAmount)) points or as many as follow the direction, in the background where the window takes that; scroll real uses the user's own mouse. A point x,y works too, and with no element, scroll down, it scrolls over the middle of the window.",
            examples: [#"scroll "Messages" down 600"#, "scroll down"]
        ),
        Verb(
            word: "swipe",
            forms: [CommandHelp(form: "swipe <el> <dir>", meaning: "swipe with a finger, on a phone: up shows what is below")],
            detail: "The direction is the finger's. It goes \(Int(scrollAmount)) points or as many as follow the direction. A point x,y works too.",
            examples: [#"swipe "Card" left 200"#]
        ),
        Verb(
            word: "drag",
            forms: [CommandHelp(form: "drag <el> to <el>", meaning: "drag one thing onto another")],
            detail: "It uses the user's own mouse. Either end can be a point x,y; cmd, shift, opt or ctrl before the first is held down. hold <seconds> after the second presses that long before moving, for what has to be picked up first. in <window title or ID> at the end drops it in another window, and in <app> in another app.",
            examples: [#"drag "Report" to "Archive""#, #"drag "Card" to "Done" hold 1"#, #"drag "photo.png" to "Attachments" in "New message""#]
        ),
        Verb(
            word: "menu",
            forms: [CommandHelp(form: "menu <path>", meaning: "choose a menu bar command, written like: menu File > Save")],
            detail: "It brings the app to the front. A path that starts with extras chooses from the app's icon on the right of the menu bar, and menu real extras > <name> clicks the icon with the user's own mouse, for one that opens only on a click; a menu really called extras, or a title that holds >, goes in double quotes.",
            examples: ["menu Edit > Find > Find…", #"menu Go > "A > B""#, "menu real extras > Timer"]
        ),
        Verb(
            word: "menus",
            forms: [CommandHelp(form: "menus [<path>]", meaning: "list the menu bar, or one menu")],
            detail: "An item with › opens a submenu. menus extras lists the app's icons on the right of the menu bar, and menus extras > <name> one's menu.",
            examples: ["menus File > Open Recent"]
        ),
        Verb(
            word: "windows",
            forms: [CommandHelp(form: "windows", meaning: "list the app's windows: ID, title, size, place, state")],
            detail: "Name another window by its ID or title in the call to work in it.",
            examples: ["windows"]
        ),
        Verb(
            word: "window",
            forms: [CommandHelp(form: "window <what>", meaning: "activate, move <x>,<y>, resize <w>,<h>, minimize, restore, fullscreen, exit-fullscreen or close")],
            detail: "The place is the window's top-left corner on the screen, in points. Only activate brings it to the front.",
            examples: ["window resize 900,600"]
        ),
        Verb(
            word: "tabs",
            forms: [CommandHelp(form: "tabs", meaning: "list a browser window's tabs")],
            detail: "It also gives the address of the page showing, and the window's browser profile when the browser names it.",
            examples: ["tabs"]
        ),
        Verb(
            word: "tab",
            forms: [CommandHelp(form: "tab <el>", meaning: "show a tab, named by its title or ref")],
            detail: "Part of the title will do when no other tab holds it. tab next and tab previous show the one beside it; for a tab called that, put the title in double quotes.",
            examples: [#"tab "Inbox""#, "tab next"]
        ),
        Verb(
            word: "close-tab",
            forms: [CommandHelp(form: "close-tab <el>", meaning: "close a tab")],
            detail: "It presses the Close button inside the tab, so other tabs stay as they are; a tab that shows none is refused.",
            examples: [#"close-tab "Inbox""#]
        ),
        Verb(
            word: "reload",
            forms: [CommandHelp(form: "reload", meaning: "load the page again")],
            detail: "It sends \(shortcutKey)+r to the window.",
            examples: ["reload"]
        ),
        Verb(
            word: "go",
            forms: [CommandHelp(form: "go <url> [in <tab>]", meaning: "load a web address in the browser's tab that shows, or in another, which then shows")],
            detail: "It works in Safari and in Chrome and the browsers made from the same source, in the background, through the window's address bar; launch <url> opens an address with any app that takes one. On Linux it works in Firefox, and in Chrome with the real keyboard, which brings the window to the front; open <url> stays in the background in both. An address is http, https, file or about:blank, and a name like example.com gets https://. The tab is named by its title in double quotes or its ref; without one, a tab that has changed since your last line in the window isn't replaced. The reply gives the page's title, or says that it is still loading; a page that doesn't load fails the line.",
            examples: ["go example.com", #"go https://example.com/list in "Orders""#]
        ),
        Verb(
            word: "open",
            forms: [CommandHelp(form: "open <url>", meaning: "open a tab at a web address in the browser's window")],
            detail: "It is go in a new tab, which then shows: help go says more. On Linux the browser opens it in the window that was used last. To open a file with an app, write launch <file>.",
            examples: ["open https://example.com"]
        ),
        Verb(
            word: "launch",
            forms: [CommandHelp(form: "launch [<file or url> …]", meaning: "start the app when it isn't running, or open files or web addresses with it")],
            detail: "An app that runs without a window opens one. A web address opens in a tab, never in a window where another agent works. Options, after any files and addresses: new starts another copy; activate brings it to the front; idle lets it be slowed when covered; appearance=light or dark, language=fr, locale=fr_FR, arg=<argument> and env=<name>=<value>, each as often as needed, and timeout=<seconds> to wait for a window. They apply only to a copy this line starts. Put a value with spaces in double quotes.",
            examples: [#"launch "~/My notes.txt" appearance=dark arg=--verbose env=DEBUG=1"#]
        ),
        Verb(
            word: "quit",
            forms: [CommandHelp(form: "quit", meaning: "quit the app")],
            detail: "quit force kills it, and unsaved work is lost.",
            examples: ["quit"]
        ),
        Verb(
            word: "clipboard",
            forms: [CommandHelp(form: "clipboard", meaning: "the clipboard's text")],
            detail: "It says what is there when it isn't text, and never gives what a password manager put there.",
            examples: ["clipboard"]
        ),
        Verb(
            word: "device",
            forms: [CommandHelp(form: "device <what>", meaning: "on app sim:<device> or android:<device>: list, boot, shutdown, install <path>, launch <app id>, open <url>, button <name> and more in help device")],
            detail: "Its actions: "
                + DeviceLine.Action.allCases.map { String(DeviceLine.form($0).dropFirst("device ".count)) }.joined(separator: "; ")
                + ". push and pasteboard are for simulators. device list works with no app too, and lists both kinds.",
            examples: ["device location 37.33,-122.03"]
        ),
        Verb(
            word: "build",
            forms: [
                CommandHelp(form: "build [<scheme>] [run]", meaning: "build an Xcode project, and run it"),
                CommandHelp(form: "build status <id>", meaning: "how that build is doing"),
            ],
            detail: "It builds for the simulator when the app is sim:<device>, else for what the scheme runs on; mac builds for this Mac. Options: project=<path>, workspace=<path>, configuration=Release, directory=<path> to look for a project in. It answers at once with the build's ID; the command line and flows wait for the build to end instead.",
            examples: ["build MyApp run directory=~/Code/MyApp"]
        ),
        Verb(
            word: "record",
            forms: [
                CommandHelp(form: "record start [<file>]", meaning: "film the app's windows"),
                CommandHelp(form: "record stop", meaning: "end the film, and say where it is"),
                CommandHelp(form: "record frames <file>", meaning: "save stills of a film"),
            ],
            detail: "record start [<file>] [max=<seconds>] answers with the recording's ID and its file, a .mov of Otto's own when none is named; it stops by itself after 600 seconds or max. record stop [<id>] ends that one, or all of yours. record frames <file> [every=<seconds>] [folder=<path>] saves a PNG for each second, or as often as every says, in a folder beside the film.",
            examples: ["record start ~/Desktop/demo.mov max=60", "record frames ~/Desktop/demo.mov every=5"]
        ),
        Verb(
            word: "help",
            forms: [CommandHelp(form: "help [<command>]", meaning: "a command's options, with an example")],
            detail: "help alone lists the commands.",
            examples: ["help launch"]
        ),
    ]

    /// The command list's lines, with those about pictures when `pictures`.
    static func commandLines(pictures: Bool) -> [String] {
        verbs.flatMap(\.forms).filter { pictures || !$0.pictures }.map(\.line)
    }

    /// What `help` answers: every line of the command list in short form, or what there is to know
    /// of one command, with the lines about pictures when `pictures`.
    static func help(_ word: String?, pictures: Bool = true) -> String {
        guard let word else {
            let forms = verbs.flatMap(\.forms).filter { pictures || !$0.pictures }.map { "\($0.form): \($0.meaning)" }
            return (forms + [elementSentence, replySentence]).joined(separator: " | ")
        }
        return verbs.first { $0.word == word }?.help(pictures: pictures) ?? unknown(word, pictures: pictures)
    }

    /// What the list says `<el>` is.
    static let elementSentence =
        #"<el> is the element's label in double quotes, like "Save"; its role and label, like button "Save", when a label is shared; exactly "Save", or button exactly "Save", for that label and no longer one; its identifier, like #save; or its ref, copied from a listing exactly as it is written there."#

    /// What the list says the marks of the replies mean.
    static let replySentence =
        "A reply that starts with = says what changed, and where the keyboard focus went if it moved. One that starts with ! says why the line failed: the lines before it ran, and the lines after it were not run. A line that starts with ~ is a change that landed after the reply."
}
