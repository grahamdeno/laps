import XCTest
@testable import RecapLaps

/// A photo or file with a message (0.78). Made-up content only.
final class AttachmentTests: XCTestCase {
    private func turn(_ q: String, _ a: [TurnAttachment]? = nil, answer: String? = "Yes") -> Discussion.Turn {
        var t = Discussion.Turn(id: UUID(), askedAt: Date(), question: q, answer: answer)
        t.attached = a
        return t
    }

    func testOlderConversationsLoadAndNewOnesComeBackWhole() throws {
        var d = Discussion()
        d.turns = [turn("What's on the board?", [TurnAttachment(kind: "photo"), TurnAttachment(kind: "pdf", name: "Plan.pdf")])]
        let data = try MeetingStore.encoder.encode(d)
        XCTAssertEqual(try MeetingStore.decoder.decode(Discussion.self, from: data).turns[0].attached, d.turns[0].attached)
        d.turns[0].attached = nil
        let old = try MeetingStore.encoder.encode(d)
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("attached"))
        XCTAssertEqual(try MeetingStore.decoder.decode(Discussion.self, from: old).turns.count, 1)
    }

    /// An older version that saves the conversation drops what was sent; joining puts it back, whichever copy is newer.
    func testJoiningKeepsWhatWasSent() {
        let sent = [TurnAttachment(kind: "photo")]
        var a = Discussion()
        a.turns = [turn("What's on the board?", sent, answer: nil)]
        var b = a
        b.turns[0].attached = nil
        b.turns[0].answer = "Two boxes"
        b.updatedAt = a.updatedAt.addingTimeInterval(60)
        for m in [Discussion.merge(a, b), Discussion.merge(b, a)] {
            XCTAssertEqual(m.turns[0].attached, sent)
            XCTAssertEqual(m.turns[0].answer, "Two boxes")
        }
    }

    func testAFollowUpStillSeesItForAWhile() {
        let sent = [TurnAttachment(kind: "photo")]
        var list = [turn("Board", sent), turn("And then?")]
        XCTAssertEqual(TurnAttachment.recent(list), sent)
        list += [turn("a"), turn("b"), turn("c")]
        XCTAssertTrue(TurnAttachment.recent(list).isEmpty)
    }

    func testWhatHeSaysHeIsReading() {
        XCTAssertEqual(TurnAttachment.reading([TurnAttachment(kind: "photo")]), "Reading your photo")
        XCTAssertEqual(TurnAttachment.reading([TurnAttachment(kind: "photo"), TurnAttachment(kind: "photo")]), "Reading your 2 photos")
        XCTAssertEqual(TurnAttachment.reading([TurnAttachment(kind: "pdf", name: "Plan.pdf")]), "Reading Plan.pdf")
        XCTAssertNil(TurnAttachment.reading([]))
    }

    @MainActor func testKeptAndReadWithoutAddresses() throws {
        let was = PhotoStore.attachments
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        PhotoStore.attachments = dir
        defer { PhotoStore.attachments = was; try? FileManager.default.removeItem(at: dir) }
        let d = GiveDraft.words("From: Dana Reyes <dana@example.com>\nSent: Tuesday, December 29, 2026 1:12 PM\nSubject: Cutover moved\n\nWrite to dana@example.com about January 26.")
        let kept = try XCTUnwrap(TalkFiles.keep([d]))
        XCTAssertEqual(kept.count, 1)
        let said = TalkFiles.blocks(kept, earlier: false).compactMap { $0["text"] as? String }.joined(separator: "\n")
        XCTAssertTrue(said.contains("January 26"))
        XCTAssertFalse(said.contains("@"))
        let board = try XCTUnwrap(Demo.board())
        let photo = try XCTUnwrap(TalkFiles.keep([board]))
        XCTAssertEqual(TalkFiles.blocks(photo, earlier: false).last?["type"] as? String, "image")
        PhotoStore.delete(photo[0].id)
        // Not on this device: said, never guessed.
        XCTAssertTrue((TalkFiles.blocks(photo, earlier: false).last?["text"] as? String)?.contains("isn't on this device") == true)
    }
}
