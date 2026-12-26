import XCTest
@testable import RecapLaps

// Chat about an action (0.9.1). Made-up names only.

@MainActor
final class ActionChatTests: XCTestCase {
    func testEmailDraftParses() {
        let reply = """
        Here's a short note asking for the list.

        DRAFT EMAIL
        TO: Dana Hartwell, Sam K.
        SUBJECT: Access list for the garden shed
        BODY:
        Hi Dana,

        Could you send the access list by [day]?

        Thanks,
        Pat
        END DRAFT
        """
        let p = ActionChatReply.parse(reply)
        XCTAssertEqual(p.answer, "Here's a short note asking for the list.")
        let d = try! XCTUnwrap(p.draft)
        XCTAssertEqual(d.kind, .email)
        XCTAssertEqual(d.to, ["Dana Hartwell", "Sam K."])
        XCTAssertEqual(d.subject, "Access list for the garden shed")
        XCTAssertEqual(d.body, "Hi Dana,\n\nCould you send the access list by [day]?\n\nThanks,\nPat")
        XCTAssertEqual(d.mailSubject, "Access list for the garden shed")
    }

    func testMeetingDetailsBecomeANoteToSelf() {
        let reply = """
        DRAFT MEETING
        TITLE: Shed access sync
        LENGTH: 30 minutes
        WHO: Dana Hartwell, Sam K.
        PURPOSE: Agree who needs keys
        and by when.
        AGENDA:
        - Who needs keys
        2. Deadline
        END DRAFT
        """
        let d = try! XCTUnwrap(ActionChatReply.parse(reply).draft)
        XCTAssertEqual(d.kind, .meeting)
        XCTAssertEqual(d.subject, "Shed access sync")
        XCTAssertEqual(d.length, "30 minutes")
        XCTAssertEqual(d.purpose, "Agree who needs keys and by when.")
        XCTAssertEqual(d.agenda, ["Who needs keys", "Deadline"])
        XCTAssertEqual(d.mailSubject, "To schedule: Shed access sync")
        let body = d.mailBody(action: "Get the shed keys sorted", meetingTitle: "Garden sync", meetingDate: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertTrue(body.hasPrefix("Title: Shed access sync\nLength: 30 minutes\nWho: Dana Hartwell, Sam K.\n"))
        XCTAssertTrue(body.contains("Agenda:\n- Who needs keys\n- Deadline"))
        XCTAssertFalse(body.contains("Jonas"), "an email never says what wrote it")
        XCTAssertTrue(body.contains("For the action \u{201C}Get the shed keys sorted\u{201D} (Garden sync"))
    }

    func testMarkdownHeadingsAndProseMentionsDontConfuseIt() {
        let reply = "Draft email for Dana is below:\r\n**DRAFT EMAIL**\r\n**SUBJECT:** Keys\r\nBODY:\r\nHi Dana\r\n**END DRAFT**"
        let p = ActionChatReply.parse(reply)
        XCTAssertEqual(p.answer, "Draft email for Dana is below:")
        XCTAssertEqual(p.draft?.kind, .email)
        XCTAssertEqual(p.draft?.subject, "Keys")
        XCTAssertEqual(p.draft?.body, "Hi Dana")
    }

    func testRevisingSendsTheWholeEarlierDraft() {
        var m = Meeting.new(startedAt: Date(timeIntervalSince1970: 1_800_000_000))
        m.title = "Garden sync"
        let a = ActionItem(id: UUID(), text: "Sort the shed keys", done: false)
        let earlier = Discussion.Turn(id: UUID(), askedAt: Date(), question: "Set up a meeting", answer: "Here are the details.",
                                      draft: MailDraft(kind: .meeting, to: ["Dana"], subject: "Keys sync", length: "30 minutes",
                                                       purpose: "Agree who gets keys.", agenda: ["Who needs keys"]))
        let r = ActionChatPrompt.request(action: a, meeting: m, question: "Make it 45 minutes", earlier: [earlier],
                                         glossary: [], people: [], readerName: "")
        XCTAssertTrue(r.ask.contains("Length: 30 minutes"))
        XCTAssertTrue(r.ask.contains("- Who needs keys"))
        XCTAssertTrue(r.ask.contains("Agree who gets keys."))
        XCTAssertTrue(r.ask.hasSuffix("READER NOW:\nMake it 45 minutes"))
    }

    func testNoDraftIsJustAnAnswer() {
        let p = ActionChatReply.parse("Who should it go to?")
        XCTAssertNil(p.draft)
        XCTAssertEqual(p.answer, "Who should it go to?")
    }

    func testRecordSaysWhatMailSaidNotMore() {
        var d = MailDraft(kind: .email, to: ["Dana"], subject: "Keys")
        XCTAssertEqual(d.record(), "Email draft: Keys (to Dana). Not opened in Mail yet.")
        d.openedAt = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(d.record().hasPrefix("Email draft: Keys (to Dana). Opened in Mail, "))
        d.outcome = "Sent"
        XCTAssertTrue(d.record().contains(". Sent, "))
    }

    func testOlderDiscussionsLoadAndNewFieldsRoundTrip() throws {
        let old = #"{"id":"5B1F9E2A-1111-4222-8333-944455556666","scope":"all","turns":[{"id":"5B1F9E2A-1111-4222-8333-944455556667","askedAt":0,"question":"Q"}]}"#
        let d = try JSONDecoder().decode(Discussion.self, from: Data(old.utf8))
        XCTAssertNil(d.actionID)
        XCTAssertNil(d.turns.first?.draft)
        var n = Discussion(scope: .meeting(UUID()))
        n.actionID = UUID()
        n.turns = [Discussion.Turn(id: UUID(), askedAt: Date(), question: "Q", answer: "A",
                                   draft: MailDraft(kind: .meeting, to: ["Dana"], subject: "Sync", length: "30 minutes"))]
        let back = try JSONDecoder().decode(Discussion.self, from: JSONEncoder().encode(n))
        XCTAssertEqual(back.actionID, n.actionID)
        XCTAssertEqual(back.turns.first?.draft, n.turns.first?.draft)
    }

    func testFollowUpsGoOnTheMeetingsDoc() {
        var m = Meeting.new(startedAt: Date(timeIntervalSince1970: 1_800_000_000))
        m.title = "Garden sync"
        var chat = Discussion(scope: .meeting(m.id))
        chat.turns = [Discussion.Turn(id: UUID(), askedAt: Date(), question: "Draft an email", answer: "Here's a draft.",
                                      draft: MailDraft(kind: .email, to: ["Dana"], subject: "Keys", body: "Hi Dana"))]
        var other = Discussion(scope: .all)
        other.turns = [Discussion.Turn(id: UUID(), askedAt: Date(), question: "Q", answer: "A")]
        let follow = GoogleDrive.followUps(m, [chat, other])
        XCTAssertEqual(follow.map(\.id), [chat.id])
        let html = MeetingDoc.html(m, glossary: [], transcripts: false, followUps: follow)
        XCTAssertTrue(html.contains("<h2>Follow-ups</h2>"))
        XCTAssertTrue(html.contains("Email draft: Keys (to Dana). Not opened in Mail yet."))
        XCTAssertTrue(html.contains("Hi Dana"))
        XCTAssertTrue(MeetingDoc.discussionsHTML([other], meetings: []).contains("<h3>Q (All meetings)</h3>"))
    }
}

@MainActor
final class PendingDoneTests: XCTestCase {
    func testCheckingShowsDoneFirstAndCanBeTakenBack() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = MeetingStore(directory: dir)
        var m = Meeting.new()
        let open = ActionItem(id: UUID(), text: "Water the beds", done: false)
        let done = ActionItem(id: UUID(), text: "Fix the gate", done: true)
        m.actions = [open, done]
        store.save(m)
        let p = PendingDone.shared
        p.toggle(open, meetingID: m.id, store: store)
        XCTAssertTrue(p.isPending(open.id))
        XCTAssertEqual(store.meeting(m.id)?.actions?.first?.done, false, "Not marked done until the pause ends")
        p.toggle(open, meetingID: m.id, store: store)
        XCTAssertFalse(p.isPending(open.id), "Tapping again takes it back")
        p.toggle(done, meetingID: m.id, store: store)
        XCTAssertEqual(store.meeting(m.id)?.actions?.last?.done, false, "Unchecking a done item is immediate")
    }
}

final class GlossaryFocusTests: XCTestCase {
    private let mine = GlossaryTerm(term: "API", meaning: "a way for programs to talk")
    private let heard = GlossaryTerm(term: "PI", meaning: "planning increment", addedFrom: "Sync, Dec 1")
    private let phrase = GlossaryTerm(term: "Hose Kit", meaning: "the watering set", addedFrom: "Sync, Dec 1")
    private let unheard = GlossaryTerm(term: "Trellis", meaning: "the frame", addedFrom: "Sync, Dec 1")

    func testCallsSendConfirmedTermsAndOnlyThoseHeard() {
        let kept = GlossaryFocus.relevant([mine, heard, phrase, unheard], in: "The PI review and the hose kit; the pipeline ran.")
        XCTAssertEqual(kept.map(\.term), ["API", "PI", "Hose Kit"])
        XCTAssertEqual(GlossaryFocus.relevant([heard], in: "pipeline").count, 0, "whole words only")
        let bg = BriefPrompt.background(past: [], glossary: [mine, unheard], about: "nothing here")
        XCTAssertTrue(bg.contains("API: a way for programs to talk"))
        XCTAssertFalse(bg.contains("Trellis"))
    }

    func testOnlyTermsHeardInThreeMeetingsAreWorthALook() {
        func m(_ text: String) -> Meeting {
            var x = Meeting.new()
            x.laps = [Lap(id: UUID(), number: 1, startedAt: Date(), endedAt: Date(), transcript: text, brief: nil, briefError: nil)]
            return x
        }
        let meetings = [m("PI talk"), m("more PI"), m("PI again, trellis"), m("trellis")]
        XCTAssertEqual(GlossaryFocus.worthALook([mine, heard, unheard], meetings: meetings).map(\.term), ["PI"])
    }
}

final class BriefReadingTests: XCTestCase {
    private let full = #"{"what": "Moving the app.", "stands": "Open.", "value": ["Ask for the limit."], "terms": [{"term": "Cutover", "meaning": "The switch"}], "asked_of_you": null, "headline": "Dev first.", "facts": [{"label": "Order", "value": "Dev, test, prod"}], "why": "Risk."}"#

    func testCutOffRepliesStillRead() {
        let cut = String(full.prefix(full.count - 20))
        let b = BriefJSON.parse("Here you go:\n```json\n" + cut)
        XCTAssertEqual(b?.what, "Moving the app.")
        XCTAssertEqual(b?.headline, "Dev first.")
        XCTAssertEqual(b?.value, ["Ask for the limit."])
        let cutInKey = #"{"what": "Moving the app.", "headline": "Dev first.", "fac"#
        XCTAssertEqual(BriefJSON.parse(cutInKey)?.what, "Moving the app.")
    }

    func testTwoObjectsAndOddTypes() {
        let odd = #"{"what": "W", "value": "one thing", "topics": "Cutover", "photos": [{"number": "2", "name": "Slide"}]}"#
        let b = BriefJSON.parse(odd + "\n\nNotes: {\"x\": 1}")
        XCTAssertEqual(b?.what, "W")
        XCTAssertEqual(b?.value, ["one thing"])
        XCTAssertEqual(b?.topics, ["Cutover"])
        XCTAssertEqual(b?.photos?.first?.number, 2)
    }

    func testBrokenJsonNeverShowsRaw() {
        let broken = #"{"what": "Moving the app", "stands": "Open "now" really", "value": ["A", "B"], oops}"#
        let b = BriefJSON.parse(broken)
        XCTAssertEqual(b?.what, "Moving the app")
        XCTAssertEqual(b?.value, ["A", "B"])
        let f = BriefJSON.fallback(#""headline": oops"#)
        XCTAssertFalse(f.what.contains("\""))
    }
}
