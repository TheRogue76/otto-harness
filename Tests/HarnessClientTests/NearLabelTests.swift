@testable import HarnessClient
import Testing

@Suite struct NearLabelTests {
    private let listing = #"= w1 window "Chats" | w2 button "Kourosh" | w3 button "Shirin" | w4 button "Settings" | w5 textfield "Say \"hi\"" = "x" | w6 text "Save""#

    @Test(arguments: [("Kurosh", "Kourosh"), ("Kuroush", "Kourosh"), ("Shireen", "Shirin"), ("Shirim", "Shirin"), ("Sitting", nil), ("Setting", "Settings"), ("Settinks", "Settings"), ("Sav", nil), ("Delete", nil)])
    func aMisheardNameIsFound(said: String, meant: String?) {
        #expect(NearLabel.closest(to: said, in: NearLabel.labels(in: listing)) == meant)
    }

    @Test func labelsAreReadFromAListing() {
        #expect(NearLabel.labels(in: listing) == ["Chats", "Kourosh", "Shirin", "Settings", #"Say "hi""#, "Save"])
    }

    @Test func likenessIsByLetters() {
        #expect(NearLabel.likeness("Open the chat with Kourosh", "open the chat, with Kourosh.") == 1)
        #expect(NearLabel.likeness("Scroll down", "") == 0)
        #expect(abs(NearLabel.likeness("Open the chat with Kourosh", "open chat with Kuroush") - 17.0 / 22) < 0.001)
    }

    @Test func twoAsNearAreNotChosenBetween() {
        #expect(NearLabel.closest(to: "Row 3x", in: ["Row 31", "Row 32"]) == nil)
    }

    @Test func onlyALineThatNamesALabelIsCorrected() {
        #expect(NearLabel.corrected(#"press "kurosh""#, by: listing) == #"press exactly "Kourosh""#)
        #expect(NearLabel.corrected(#"type "kurosh""#, by: listing) == nil)
        #expect(NearLabel.corrected("press w2", by: listing) == nil)
    }

    @Test func aNameIsWholeWhenNothingGoesOnWithIt() {
        let listing = #"= w1 button "Save" | w2 button "Save As…" | w3 button "Export…" | w4 button "Sender" | w5 button "Send" | w6 menuitem "send later""#
        for said in ["save as", "Export", "sender", "send later"] { #expect(NearLabel.isWhole(said, in: listing), "\(said)") }
        for said in ["save", "Send", "Sen", "expo", "save a", "later"] { #expect(!NearLabel.isWhole(said, in: listing), "\(said)") }
        #expect(!NearLabel.isWhole("Save", in: "! nothing matches"))
    }
}
