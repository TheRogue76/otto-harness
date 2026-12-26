import Foundation
import Testing
@testable import HarnessMac

struct PageWatchTests {
    private let start = Date(timeIntervalSince1970: 1_000)

    @Test func aPageThatIsThereCostsNothing() {
        var watch = PageWatch()
        #expect(watch.next(.shown, window: 1, of: 9, buildsFromStart: false, now: start) == .fine)
        #expect(watch.hasGiven(9) && !watch.hasGiven(8))
    }

    @Test func aBrowserThatHasGivenNoPageIsAskedOnceAndThenItIsSaid() {
        var watch = PageWatch()
        #expect(watch.next(.empty, window: 1, of: 9, buildsFromStart: false, now: start) == .wake(within: PageWatch.lasting))
        #expect(watch.next(.empty, window: 1, of: 9, buildsFromStart: false, now: start.addingTimeInterval(1)) == .fine)
        #expect(watch.next(.empty, window: 1, of: 9, buildsFromStart: false, now: start.addingTimeInterval(2)) == .say)
        #expect(watch.next(.empty, window: 1, of: 9, buildsFromStart: false, now: start.addingTimeInterval(60)) == .say)
    }

    @Test func aPageThatIsGoneForAMomentIsNotMissing() {
        var watch = PageWatch()
        _ = watch.next(.shown, window: 1, of: 9, buildsFromStart: false, now: start)
        #expect(watch.next(.empty, window: 1, of: 9, buildsFromStart: false, now: start) == .wake(within: PageWatch.brief))
        #expect(watch.next(.empty, window: 1, of: 9, buildsFromStart: false, now: start.addingTimeInterval(0.5)) == .fine)
        #expect(watch.next(.shown, window: 1, of: 9, buildsFromStart: false, now: start.addingTimeInterval(1)) == .fine)
        #expect(watch.next(.empty, window: 1, of: 9, buildsFromStart: false, now: start.addingTimeInterval(9)) == .wake(within: PageWatch.brief))
    }

    @Test func aDialogIsNoMissingPage() {
        var watch = PageWatch()
        #expect(watch.next(.none, window: 1, of: 9, buildsFromStart: false, now: start) == .fine)
        #expect(!watch.hasGiven(9))
    }

    @Test func aBlankPageOfABrowserThatGivesEveryPageIsFine() {
        var watch = PageWatch()
        #expect(watch.next(.empty, window: 1, of: 9, buildsFromStart: true, now: start) == .fine)
        #expect(watch.next(.empty, window: 1, of: 9, buildsFromStart: true, now: start.addingTimeInterval(60)) == .fine)
    }

    @Test func aWindowWithoutTabsIsAskedForItsPageAndNothingIsSaid() {
        var watch = PageWatch()
        #expect(watch.next(.bare, window: 1, of: 9, buildsFromStart: false, now: start) == .wake(within: PageWatch.lasting))
        #expect(watch.next(.bare, window: 1, of: 9, buildsFromStart: false, now: start.addingTimeInterval(9)) == .fine)
        #expect(watch.next(.shown, window: 1, of: 9, buildsFromStart: false, now: start.addingTimeInterval(10)) == .fine)
        #expect(watch.hasGiven(9))
    }

    @Test func noAdviceIsToQuitTheBrowser() {
        for hasGiven in [true, false] {
            let message = HiddenTrees.missingPage(of: "Google Chrome", hasGiven: hasGiven)
            #expect(!message.lowercased().contains("quit") && !message.contains("launch"))
        }
    }
}
