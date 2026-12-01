import XCTest
@testable import BloomscrollCore

final class FeedSessionTests: XCTestCase {
    func card(_ id: String) -> Card { Card(id: id, deckID: "d", prompt: id, answer: id) }

    func ids(_ session: FeedSession) -> [String] {
        session.entries.map { entry in entry.item.id + (entry.phase == .intro ? ":intro" : "") }
    }

    func testNewCardIsShownThenTested() {
        var session = FeedSession()
        session.start([.flashcard(card("a"), isNew: true), .flashcard(card("b"), isNew: false),
                       .flashcard(card("c"), isNew: false), .flashcard(card("d"), isNew: false),
                       .flashcard(card("e"), isNew: false), .end])
        let intro = session.entries[0]
        XCTAssertEqual(intro.phase, .intro)
        XCTAssertNil(session.rate(intro.id, .good), "an introduction cannot be rated")

        session.finishIntro(intro.id)
        session.finishIntro(intro.id)
        XCTAssertEqual(ids(session), ["card:a:intro", "card:b", "card:c", "card:a", "card:d", "card:e", "end"])
        XCTAssertTrue(session.finished.contains(intro.id))
        XCTAssertEqual(Set(session.entries.map(\.id)).count, session.entries.count)
    }

    func testForgottenCardComesBackBeforeTheEnd() {
        var session = FeedSession()
        session.start([.flashcard(card("a"), isNew: false), .flashcard(card("b"), isNew: false), .end])
        let first = session.entries[0]
        XCTAssertEqual(session.rate(first.id, .again)?.id, "a")
        XCTAssertNil(session.rate(first.id, .good), "a page is rated once")
        XCTAssertEqual(ids(session), ["card:a", "card:b", "card:a", "end"])
        XCTAssertEqual(session.answered[first.id], .again)

        let retry = session.entries[2]
        XCTAssertEqual(session.rate(retry.id, .good)?.id, "a")
        XCTAssertEqual(session.entries.count, 4)
        XCTAssertEqual(session.entry(after: retry.id)?.item, .end)
        XCTAssertNil(session.entry(after: session.entries[3].id))
    }

    func testANewFeedNeverReusesPageNumbers() {
        var session = FeedSession()
        session.start([.flashcard(card("a"), isNew: false), .end])
        let old = Set(session.entries.map(\.id))
        _ = session.rate(session.entries[0].id, .good)
        session.start([.flashcard(card("a"), isNew: true), .end], skipIntro: true)
        XCTAssertTrue(old.isDisjoint(with: session.entries.map(\.id)))
        XCTAssertTrue(session.answered.isEmpty)
        XCTAssertEqual(session.entries[0].phase, .normal)
    }
}
