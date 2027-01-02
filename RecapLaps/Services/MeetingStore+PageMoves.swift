import Foundation

// People, teams, projects, meetings and reports (0.84, drawings 118 to 124). He never rates a person, and never says someone is free: only what was heard in meetings or read in Jira.

extension MeetingStore {
    private func write(_ t: Tell) { UndoCenter.shared.telling = t }
    private func them(_ name: String) -> String { KnowHow.plain(MeetingFocus.matchPerson(name, people: people)?.name ?? name) }

    private func rowLine(_ r: RankedActions.Row, who: Bool, now: Date) -> PageMove.Line {
        let late = FrontLines.daysLate(r.input.due, now: now) > 0, due = FrontLines.due(r.input.due, now: now)
        return .init(r.item.text, who ? "\(FrontLines.short(r.item.owner ?? "")), \(Tell.lower(due))" : due, warn: late, id: r.id.uuidString, open: { AskAnywhere.shared.go = .thing("action", r.id.uuidString) })
    }

    /// What's between the user and some people: theirs late first, and the user's for them.
    private func between(_ names: Set<String>) -> (theirs: [RankedActions.Row], mine: [RankedActions.Row]) {
        (FrontLines.latestFirst(followedRows.filter { r in r.item.mine != true && !(r.item.owner ?? "").isEmpty && names.contains(them(r.item.owner ?? "")) }) { $0.input.due },
         FrontLines.latestFirst(followedRows.filter { r in r.item.mine == true && (r.input.waitingOn.map { names.contains(them($0)) } ?? false) }) { $0.input.due })
    }

    private func reach(_ who: String, _ t: Tell, question: String, now: Date, into m: inout PageMove) {
        let first = MeetingBrief.first(who)
        guard let n = nextWith(who, now: now), !AskAt.questions(MeetingBrief.id(n.title, n.start)).contains(question) else {
            m.draft = t.words; m.main = .init("Open message to \(first)") { [weak self] in self?.write(t) }
            return
        }
        m.main = .init(MoveWords.askButton(first, n.start, now: now)) { [weak self] in self?.askThere(question, n) }
        m.small.append(.init("Write to \(first) now") { [weak self] in self?.write(t) })
    }

    // MARK: A person

    func move(person name: String, now: Date = Date()) -> PageMove {
        var p = PageMove()
        let first = MeetingBrief.first(name), b = between([them(name)]), next = nextWith(name, now: now)
        let see = next.map { " You see \(first) \(MoveWords.when($0.start, now: now))." } ?? ""
        let lateTheirs = b.theirs.first.map { FrontLines.daysLate($0.input.due, now: now) } ?? 0, lateMine = b.mine.first.map { FrontLines.daysLate($0.input.due, now: now) } ?? 0
        let minePressing = b.mine.first.map { r in r.input.due.map { $0.timeIntervalSince(now) < 86_400 } ?? false } ?? false
        let away = knowHow.facts(name).flatMap { $0.isAway(now) ? $0.awayUntil : nil }
        if let away { p.standing = .init(words: "Away until \(ThingStory.day(away))", level: .unknown) }
        let waiting = PageMove.Part(title: "You\u{2019}re waiting for", lines: b.theirs.prefix(3).map { rowLine($0, who: false, now: now) })
        let owed = PageMove.Part(title: "\(first) is waiting for", lines: b.mine.prefix(3).map { rowLine($0, who: false, now: now) })
        let asks = toAsk(name).flatMap { $0.open.map(\.text) }
        let raise = PageMove.Part(title: "Next time you talk", lines: asks.prefix(3).enumerated().map { i, a in .init(a, "", id: "ask\(i)", open: { AskAnywhere.shared.go = .askPerson(name) }) })
        if let r = b.mine.first, minePressing || lateMine > 0, lateMine >= lateTheirs {
            p.head = "You owe \(first) something" + (lateMine > 0 ? "" : " today")
            p.stand = "\(MeetingBrief.ended(r.item.text)) \(FrontLines.due(r.input.due, now: now)).\(see)"
            p.main = .init("Help me with it") { AskAnywhere.shared.go = .sheet(r.id) }
            p.small = [.init("It\u{2019}s done") { [weak self] in TubeDrums.play(.done); self?.setAction(meetingID: r.meeting.id, actionID: r.id, done: true) }]
            p.after = [PageMove.Part(title: owed.title, lines: Array(owed.lines.dropFirst())), waiting, raise]
        } else if let r = b.theirs.first, lateTheirs > 0 || r.input.due != nil || b.theirs.count > 1 {
            let holds = self.waiting(for: .action(r.id)).compactMap { thingName($0)?.title }.first
            p.head = holds.map { "\($0) is waiting on \(first)" } ?? (lateTheirs > 0 ? "\(first) has something late" : "You\u{2019}re waiting on \(first)")
            p.stand = "\(MeetingBrief.ended(r.item.text)) \(FrontLines.due(r.input.due, now: now)).\(see)"
            p.parts = [waiting, owed]
            if away == nil { reach(name, statusTell(r), question: "Where are we on \(Tell.about(r.item.text))?", now: now, into: &p) }
            p.small.append(.init("\(first) answered") { [weak self] in guard let self else { return }; AskAnywhere.shared.start(self, about: AskAbout.page(.person(name), self)) })
            p.after = [raise]
        } else if knowHow.area(of: name).isEmpty, !isOffTeams(name), (people.first { KnowHow.plain($0.name) == KnowHow.plain(name) }?.role ?? "").isEmpty, knowHow.facts(name)?.known == nil {
            let met = keptMeetings.filter { MeetingBrief.isHere(name, $0.attendees ?? []) }.count
            p.head = "I don\u{2019}t know \(first) yet"
            p.stand = (met == 0 ? "I\u{2019}ve only heard the name." : "\(first) has been in \(met) \(met == 1 ? "meeting" : "meetings").") + see
            if let t = myWork().likelyTeam(name) {
                p.ask = "Is \(first) on \(t)?"
                p.answers = [.init("Yes") { [weak self] in self?.putOnTeam([name], t) }]
            } else { p.ask = "What team is \(first) on?" }
            p.answers += [.init(p.answers.isEmpty ? "Tell you" : "Another team") { [weak self] in guard let self else { return }; AskAnywhere.shared.go = .details(.person(name)); _ = self },
                          .init("I don\u{2019}t know") { [weak self] in self?.editFacts(name, "Not known yet") { $0.known = .notYet } }]
            p.after = [waiting, raise]
        } else {
            p.head = b.theirs.isEmpty && b.mine.isEmpty ? "Nothing open with \(first)" : "Nothing pressing with \(first)"
            p.stand = "Nothing for you to do here.\(see)"
            let doing: [PageMove.Line] = onProjects(name, now: now).prefix(3).map { o in PageMove.Line(o.project, o.words, warn: o.late, open: { AskAnywhere.shared.go = .project(o.project) }) }
            let covers: [PageMove.Line] = goTo(name).prefix(3).map { PageMove.Line($0.0, $0.1) }
            p.after = [waiting, owed, raise]
            p.after.append(PageMove.Part(title: "What \(first) is working on", lines: doing))
            p.after.append(PageMove.Part(title: "Go to \(first) for", lines: covers))
        }
        return p
    }

    private func goTo(_ name: String) -> [(String, String)] {
        let k = KnowHow.plain(name)
        var out: [(String, String)] = knowHow.areas.filter { $0.lead.map(KnowHow.plain) == k }.map { ($0.name, "Leads it") }
        let theirs = knowHow.covers.filter { $0.yes && KnowHow.plain($0.person) == k }
        for (area, list) in Dictionary(grouping: theirs, by: \.area).sorted(by: { $0.key < $1.key }) {
            let everywhere = list.contains { $0.project == nil }
            out.append((area, everywhere ? "On every project" : list.compactMap(\.project).joined(separator: ", ")))
        }
        return out
    }

    // MARK: A team

    var myTeam: FunctionalArea? { knowHow.myTeam.flatMap { k in knowHow.areas.first { $0.id == k } } }
    func setMyTeam(_ id: String?) {
        let was = knowHow.myTeam
        changeKnowHow { $0.myTeam = id }
        UndoCenter.shared.record(id == nil ? "Not your team" : "Your team") { [weak self] in self?.changeKnowHow { $0.myTeam = was } }
    }

    func move(team a: FunctionalArea, now: Date = Date()) -> PageMove {
        var p = PageMove()
        let w = teamWork(a), all = w.own + w.projects.flatMap(\.items)
        let names = Set(a.everyone.map(them)), b = between(names)
        func due(_ x: (meeting: Meeting, item: ActionItem)) -> Date? { ActionDue.date(from: x.item.due, meetingDate: x.meeting.startedAt) }
        func line(_ x: (meeting: Meeting, item: ActionItem)) -> PageMove.Line { .init(x.item.text, due(x) == nil ? "No date" : FrontLines.due(due(x), now: now), warn: FrontLines.daysLate(due(x), now: now) > 0, id: x.item.id.uuidString, open: { AskAnywhere.shared.go = .thing("action", x.item.id.uuidString) }) }
        var seen = Set<UUID>()
        let bare = all.filter { Self.isNobodys($0.item) && seen.insert($0.item.id).inserted }
        if a.everyone.isEmpty {
            p.head = "I don\u{2019}t know who\u{2019}s on \(a.name)"
            p.stand = all.isEmpty ? "So I have nobody to send you to." : "\(all.count) \(all.count == 1 ? "thing is" : "things are") waiting on them, and I have nobody to send you to."
            p.parts = [.init(title: "Waiting on them", lines: all.prefix(4).map(line))]
            p.ask = "Who should you go to?"
            p.answers = [.init("Add someone") { AskAnywhere.shared.go = .details(.area(a.id)) }]
            return p
        }
        if knowHow.myTeam == a.id {
            p.head = bare.isEmpty ? "Everything has someone" : bare.count == 1 ? "One thing has nobody" : "\(bare.count) things have nobody"
            p.stand = bare.isEmpty ? "Nothing for you to do here." : "Everything else I know of is taken."
            p.parts = [.init(title: bare.count == 1 ? "Nobody has this" : "Nobody has these", lines: bare.prefix(5).map { x in
                var l = line(x)
                if let who = wouldTake(x.item, in: x.meeting), !(knowHow.facts(who)?.isAway(now) ?? false) { l.act = .init("Give it to \(MeetingBrief.first(who))") { [weak self] in self?.give(x.item, meetingID: x.meeting.id, to: who) } }
                return l
            })]
            let week = now.addingTimeInterval(7 * 86_400)
            var each: [PageMove.Line] = []
            for n in a.everyone where !isMe(n) {
                let who = them(n)
                let theirs = followedRows.filter { r in r.item.mine != true && them(r.item.owner ?? "") == who && (r.input.due ?? .distantFuture) < week }
                var words: [String] = []
                if let f = knowHow.facts(n), f.isAway(now), let back = f.awayUntil { words.append("Away until \(ThingStory.day(back))") }
                if theirs.isEmpty { words.append("Nothing I know of") } else {
                    var w = theirs.count == 1 ? "1 thing" : "\(theirs.count) things"
                    if let next = theirs.compactMap(\.input.due).min() { w += ", first \(Tell.lower(FrontLines.due(next, now: now)))" }
                    words.append(w)
                }
                each.append(PageMove.Line(GoesBy.shown(n), words.joined(separator: ". "), open: { AskAnywhere.shared.go = .person(n) }))
            }
            p.after = [PageMove.Part(title: "This week", lines: each)]
            return p
        }
        let first = PageMove.Part(title: "Go to first", lines: (a.lead.map { l in [.init(GoesBy.shown(l), "Leads the team", open: { AskAnywhere.shared.go = .person(l) })] } ?? []))
        let on = PageMove.Part(title: "On the team", lines: a.members.prefix(6).map { n in .init(GoesBy.shown(n), people.first { KnowHow.plain($0.name) == KnowHow.plain(n) }?.role ?? "", open: { AskAnywhere.shared.go = .person(n) }) })
        let yours = PageMove.Part(title: "They\u{2019}re waiting for", lines: b.mine.prefix(3).map { rowLine($0, who: false, now: now) })
        if let r = b.theirs.first, FrontLines.daysLate(r.input.due, now: now) > 0, let who = r.item.owner {
            let projects = r.item.projects(in: r.meeting).first
            p.head = "\(projects ?? "You") \(projects == nil ? "are" : "is") waiting on \(a.name)"
            p.stand = "\(MeetingBrief.ended(r.item.text)) \(FrontLines.short(who)) has it. \(FrontLines.due(r.input.due, now: now))."
            p.parts = [.init(title: "You\u{2019}re waiting for", lines: b.theirs.prefix(3).map { rowLine($0, who: true, now: now) }), yours]
            if isKnown(who) { reach(who, statusTell(r), question: "Where are we on \(Tell.about(r.item.text))?", now: now, into: &p) }
            p.after = [first, on]
        } else {
            p.head = "Nothing stuck with \(a.name)"
            p.stand = "Nothing for you to do here."
            p.after = [first, .init(title: "What they\u{2019}re doing for you", lines: b.theirs.prefix(4).map { rowLine($0, who: true, now: now) }), yours, on]
        }
        if knowHow.myTeam == nil, knowHow.area(of: AppSettings.userName).contains(where: { $0.id == a.id }) {
            p.ask = "Is this your team?"; p.answers = [.init("Yes") { [weak self] in self?.setMyTeam(a.id) }, .init("No") { [weak self] in self?.setMyTeam("") }]
        }
        return p
    }

    // MARK: A project

    /// `status`: sets it, for the user to pick.
    func move(project page: ProjectStatus, now: Date = Date(), setStatus: @escaping () -> Void) -> PageMove {
        var p = PageMove()
        let name = page.name, signals = statusSignals(page), level = page.level
        func rest(_ r: String?, _ label: String) {
            editProject(name, label: label) { $0.rest = r; $0.restAt = Date() }
        }
        if page.isResting {
            p.standing = .init(words: (page.rest == "hold" ? "On hold" : "Finished") + (page.restAt.map { " since \(ThingStory.day($0))" } ?? ""), level: .unknown)
            p.head = page.rest == "hold" ? "You put this on hold" : "You said this is finished"
            p.stand = "I don\u{2019}t ask about it, and it stays out of Today."
            p.main = .init("Bring it back") { rest(nil, "\(name) is back") }
            return p
        }
        let word: String = level == .unknown ? "I can\u{2019}t tell" : level.words
        let said = page.levelSetByUser == true ? page.levelChangedAt.map { ", you said \(ThingStory.day($0))" } ?? ", you said" : ""
        p.standing = .init(words: word + said, level: level == .onTrack ? .fine : level == .unknown ? .unknown : .warn)
        let dates = MilestoneOrder.rows(page.open(.milestone).filter { $0.outOfPlan != true && $0.asideAt == nil }), ahead = dates.filter { ($0.due ?? .distantPast) >= Calendar.current.startOfDay(for: now) }
        let why = StatusReport.say(page, signals: signals), rows = rankedActions(for: name)
        let last = ([page.lastMeetingDate].compactMap { $0 } + page.items.flatMap { $0.sources.map(\.date) }).max()
        let late = FrontLines.latestFirst(rows.filter { FrontLines.daysLate($0.input.due, now: now) > 0 }) { $0.input.due }
        let bare = page.open(.risk).filter { $0.outOfPlan != true && $0.holder == nil && ($0.likelihood ?? 0) * ($0.impact ?? 0) >= 6 }
        func stuckOn(_ r: RankedActions.Row) {
            let who = r.item.owner ?? ""
            if r.item.mine == true {
                p.main = .init("Help me with it") { AskAnywhere.shared.go = .sheet(r.id) }
                p.small = [.init("It\u{2019}s done") { [weak self] in self?.setAction(meetingID: r.meeting.id, actionID: r.id, done: true) }]
            } else if isKnown(who) { reach(who, statusTell(r), question: "Where are we on \(Tell.about(r.item.text))?", now: now, into: &p) }
            else { p.main = .init("Find someone for it") { AskAnywhere.shared.go = .thing("action", r.id.uuidString) } }
        }
        // His word, and what was heard or imported since.
        let since = page.levelChangedAt ?? .distantPast
        let newer = rows.filter { FrontLines.daysLate($0.input.due, now: now) > 0 && ($0.input.due ?? .distantPast) > since }
        if page.levelSetByUser == true, level == .onTrack, !signals.isEmpty || newer.count > 1 {
            p.head = "This may not be on track now"
            p.stand = "Some things changed since you said so."
            var what: [PageMove.Line] = signals.map { PageMove.Line($0) }
            for r in newer.prefix(3) { what.append(rowLine(r, who: true, now: now)) }
            p.parts = [PageMove.Part(title: "What changed", lines: what)]
            p.ask = "What would you call it?"
            p.answers = [ProjectStatus.Level.atRisk, .offTrack, .onTrack].map { l in .init(l == .onTrack ? "Still on track" : l.words) { [weak self] in self?.setStatus(l, reason: l == .onTrack ? page.levelReason ?? "" : "", in: name); if l == .onTrack { self?.editProject(name, label: "Still on track") { $0.levelChangedAt = Date() } } } }
            return p
        }
        if let last, MoveWords.isQuiet(last, now: now) {
            if page.levelSetByUser != true { p.standing = .init(words: "I can\u{2019}t tell", level: .unknown) }
            p.head = "Nobody has talked about this for \(MoveWords.ago(last, now: now).replacingOccurrences(of: " ago", with: ""))"
            p.stand = "The last time was \(ThingStory.day(last))."
            if let r = rows.first, let o = r.item.owner, !o.isEmpty { p.stand += " \(FrontLines.short(o)) had this: \(MeetingBrief.ended(Tell.lower(r.item.text)))" }
            var could: [String] = rows.compactMap(\.item.owner)
            if let l = page.lead { could.append(l) }
            if let who = could.first(where: { isKnown($0) }) {
                let t = Tell(who: who, project: name, words: "\(MeetingBrief.greet(who)), where does \(name) stand? I haven\u{2019}t heard anything since \(ThingStory.day(last)).", subject: "\(name): where are we?")
                p.draft = t.words; p.main = .init("Open message to \(MeetingBrief.first(who))") { [weak self] in self?.write(t) }
            }
            p.small += [.init("It\u{2019}s on hold") { rest("hold", "\(name) is on hold") }, .init("It\u{2019}s finished") { rest("finished", "\(name) is finished") }]
            return p
        }
        let coming = PageMove.Part(title: "Coming up", lines: ahead.prefix(2).map { r in
            .init(ProjectLine.title(r.item.text), [r.due.map { ThingStory.day($0) }, r.item.holder.map { "\($0) has it" }].compactMap { $0 }.joined(separator: ". "), id: r.item.id.uuidString, open: { AskAnywhere.shared.go = .thing("line", r.item.id.uuidString) }) })
        func isNew(_ i: ProjectStatus.Item) -> Bool { now.timeIntervalSince(i.updatedAt) < 7 * 86_400 && i.asideAt == nil && (i.closed || i.kind == .decision || ItemHistory.headline(i) != nil) }
        func became(_ i: ProjectStatus.Item) -> String {
            guard i.closed else { return ItemHistory.headline(i) ?? "Decided" }
            return i.kind == .risk ? "Not a risk any more" : i.kind == .decision ? "No longer true" : "Done"
        }
        let changed = page.items.filter(isNew).sorted { $0.updatedAt > $1.updatedAt }.prefix(3)
        let week = PageMove.Part(title: "Changed this week", lines: changed.map { i in PageMove.Line(ProjectLine.title(i.text), became(i), id: i.id.uuidString, open: { AskAnywhere.shared.go = .thing("line", i.id.uuidString) }) })
        if level == .atRisk || level == .offTrack || !late.isEmpty || !bare.isEmpty {
            p.head = why.isEmpty ? (late.first.map { "\($0.item.text) is late" } ?? "A serious risk has nobody") : MeetingBrief.ended(why)
            var used: UUID?
            if let r = late.first { used = r.id; p.stand = "\(MeetingBrief.ended(r.item.text)) \(r.item.mine == true ? "It\u{2019}s yours." : Self.isNobodys(r.item) ? "Nobody has it." : "\(FrontLines.short(r.item.owner ?? "")) has it.") \(FrontLines.due(r.input.due, now: now))."; stuckOn(r) }
            else if let b = bare.first { p.stand = "Nobody has this risk: \(MeetingBrief.ended(Tell.lower(b.text)))"; p.main = .init("Find someone for it") { AskAnywhere.shared.go = .thing("line", b.id.uuidString) } }
            else if let r = rows.first { used = r.id; p.stand = "Next: \(MeetingBrief.ended(Tell.lower(r.item.text)))"; stuckOn(r) }
            var then: [PageMove.Line] = late.filter { $0.id != used }.prefix(2).map { rowLine($0, who: $0.item.mine != true, now: now) }
            if !late.isEmpty { for b in bare.prefix(2) { then.append(PageMove.Line(b.text, "A risk nobody has", warn: true, id: b.id.uuidString, open: { AskAnywhere.shared.go = .thing("line", b.id.uuidString) })) } }
            p.after = [PageMove.Part(title: "After that", lines: Array(then.prefix(2))), coming]
            return p
        }
        p.head = ahead.first.flatMap { r in r.due.map { "\(ProjectLine.title(r.item.text)), \(ThingStory.day($0))" } } ?? (level == .unknown ? "I don\u{2019}t know enough yet" : "Nothing is in the way")
        p.stand = level == .unknown ? "Nobody has said how it\u{2019}s going." : "Nothing for you to do here."
        if level == .unknown { p.small = [.init("Set the status", setStatus)] }
        p.after = [coming, week]
        return p
    }

    // MARK: A meeting, later

    /// A finished meeting with nothing waiting for a yes: for finding your way back.
    func move(past m: Meeting, now: Date = Date()) -> PageMove {
        var p = PageMove()
        let r = m.record, with = MeetingLine.people(m, me: AppSettings.userName)
        let minutes = m.endedAt.map { max(1, Int($0.timeIntervalSince(m.startedAt) / 60)) }
        if m.given == nil, m.summary == nil, m.laps.isEmpty {
            p.head = "I don\u{2019}t know what happened here"
            p.stand = "\(MoveWords.ago(m.startedAt, now: now).capitalizedFirst)\(with.isEmpty ? "" : ", with \(with)"). Nothing was recorded."
            return p
        }
        let first: String? = (r?.decisions ?? []).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        p.head = r?.known ?? first.map { MeetingBrief.ended($0) } ?? MeetingLine.line(m.summary)
        let about = MeetingLine.line(m.summary)
        p.stand = ThingStory.day(m.startedAt)
        if m.given == nil { if let minutes { p.stand += ", \(minutes) minutes" }; if !with.isEmpty { p.stand += ", with \(with)" } }
        p.stand += "."
        if p.head != about, !about.isEmpty { p.stand += " " + about }
        let acts = (m.actions ?? []).filter { !$0.done && !$0.isDismissed && !$0.isMaybe }
        func line(_ a: ActionItem) -> PageMove.Line {
            let d = ActionDue.date(from: a.due, meetingDate: m.startedAt), o = a.owner ?? ""
            var words: [String] = []
            if a.mine != true { words.append(o.isEmpty ? "Nobody has it" : FrontLines.short(o)) }
            if let d { words.append(FrontLines.due(d, now: now)) }
            return PageMove.Line(a.text, words.joined(separator: ", "), warn: FrontLines.daysLate(d, now: now) > 0, id: a.id.uuidString, open: { AskAnywhere.shared.go = .thing("action", a.id.uuidString) })
        }
        let answered = Set((m.answeredOpen ?? []).map { MeetingLibrary.key($0) })
        let decided: [PageMove.Line] = (r?.decisions ?? []).filter { !$0.isEmpty }.prefix(3).enumerated().map { n, t in PageMove.Line(t, "", id: "d\(n)") }
        var open: [PageMove.Line] = acts.filter { $0.mine != true }.prefix(3).map(line)
        for (n, q) in (r?.openQuestions ?? []).filter({ !answered.contains(MeetingLibrary.key($0)) }).prefix(2).enumerated() { open.append(PageMove.Line(q, "Nobody has answered", id: "q\(n)")) }
        p.parts = [PageMove.Part(title: "Yours from it", lines: acts.filter { $0.mine == true }.prefix(3).map(line)), PageMove.Part(title: "Decided", lines: decided), PageMove.Part(title: "Still open from it", lines: open)]
        return p
    }

    /// Changes, or the user's own actions, still waiting for a yes.
    func waitsForYes(_ m: Meeting) -> Bool { settleSteps(.meeting(m.id)).contains { !$0.changes.isEmpty || $0.actions.contains { $0.item.mine == true } } }

    /// What nobody took in a meeting: apart from the yes, so a yes never hands someone work.
    func move(untaken m: Meeting) -> PageMove {
        let list = (m.actions ?? []).filter { !$0.done && !$0.isDismissed && !$0.isMaybe && Self.isNobodys($0) }
        return PageMove(parts: [.init(title: list.count == 1 ? "Nobody took this" : "Nobody took these", lines: list.prefix(5).map { a in
            .init(a.text, a.due.map { "Due \($0)" } ?? "", id: a.id.uuidString, act: wouldTake(a, in: m).map { who in .init("Give it to \(MeetingBrief.first(who))") { [weak self] in self?.give(a, meetingID: m.id, to: who) } }, open: { AskAnywhere.shared.go = .thing("action", a.id.uuidString) })
        })])
    }

    private static let nothingKey = "nothingCameOf"
    /// A meeting on the calendar that's over, and nothing was recorded near it. Asked once.
    func wasMissed(_ m: UpcomingMeeting, now: Date = Date()) -> Bool {
        let end = m.end ?? m.start.addingTimeInterval(1800)
        return end < now && !keptMeetings.contains { abs($0.startedAt.timeIntervalSince(m.start)) < 1800 || ($0.startedAt > m.start && $0.startedAt < end) }
    }
    func move(missed m: UpcomingMeeting, now: Date = Date()) -> PageMove {
        var p = PageMove(head: "I don\u{2019}t know what happened here")
        let id = MeetingBrief.id(m.title, m.start), with = m.attendees.filter { !isMe($0) }.map(MeetingBrief.first)
        p.stand = "\(MoveWords.day(m.start, now: now).capitalizedFirst) at \(m.start.clock)" + (with.isEmpty ? "." : ", with \(MoveWords.list(Array(with.prefix(3))))" + (with.count > 3 ? " and others." : ".")) + " It wasn\u{2019}t recorded."
        p.parts = [.init(title: "You were going to ask", lines: AskAt.questions(id).prefix(4).enumerated().map { .init($1, "Still not answered", id: "a\($0)") })]
        var no = UserDefaults.standard.stringArray(forKey: Self.nothingKey) ?? []
        if no.contains(id) { p.head = "Nothing came of this one"; return p }
        p.ask = "Did anything come out of it?"
        p.answers = [.init("Tell me") { Give.shared.someoneTold(about: nil) }, .init("Add the transcript") { Give.shared.start(.file, about: nil) },
                     .init("Nothing") { [weak self] in no.append(id); UserDefaults.standard.set(Array(no.suffix(60)), forKey: Self.nothingKey); self?.objectWillChange.send() }]
        return p
    }

    // MARK: A report

    /// When this report went out, if the user said so.
    func sentReport(_ f: FiledReport) -> Told? { work.told.last { $0.words == f.text } }

    /// `mail`: opens the report in Mail, to the user or to who it's for. `sent`: the user says it went.
    func move(report f: FiledReport, now: Date = Date(), mail: @escaping (_ me: Bool) -> Void, sent: @escaping () -> Void) -> PageMove {
        var p = PageMove()
        if let a = f.advice {
            p.head = a.headline; p.stand = a.line
            let best = a.options.first { $0.best } ?? a.options.first
            p.parts = [.init(title: "I\u{2019}d do this", lines: best.map { [.init($0.title, $0.why)] } ?? []), .init(title: "Why I think so", lines: a.rests.prefix(4).map { .init($0.title, $0.detail, warn: $0.warn) })]
            if let o = best, !o.words.isEmpty, isKnown(o.who) { p.draft = o.words; p.main = .init("Open message to \(MeetingBrief.first(o.who))") { [weak self] in self?.write(Tell(who: o.who, project: "", words: o.words, subject: o.title)) } }
            p.small = [.init("Email it to me") { mail(true) }]
            p.after = [.init(title: "Or", lines: a.options.filter { $0 != best }.map { .init($0.title, $0.why) }), .init(title: "What I don\u{2019}t know", lines: a.unknown.isEmpty ? [] : [.init(a.unknown)])]
            return p
        }
        let who = work.reports.first { $0.id == f.recipe }?.who ?? "", person = everyone.first { isKnown($0) && KnowHow.plain($0) == KnowHow.plain(who) }, first = person.map(MeetingBrief.first) ?? ""
        func lines(_ l: [(title: String, was: Date, now: Date, who: String?)], _ it: String) -> [PageMove.Line] { l.map { .init("\($0.title):", it + ($0.who.map { ". \($0) said so" } ?? ""), was: ThingStory.day($0.was), now: ThingStory.day($0.now)) } }
        if let t = sentReport(f) {
            let old = stale(f.text, since: t.at)
            p.head = old.isEmpty ? "You sent this \(MoveWords.ago(t.at, now: now))" : old.count == 1 ? "One line isn\u{2019}t true any more" : "\(old.count) lines aren\u{2019}t true any more"
            p.stand = "To \(t.to), \(ThingStory.day(t.at))." + (old.isEmpty ? " No date in it has changed since." : "")
            if let o = old.first {
                p.parts = [.init(title: "What changed", lines: lines(old, "Changed after you sent it"))]
                let fixed = old.map { "\($0.title) is \(ThingStory.day($0.now)), not \(ThingStory.day($0.was))" }.joined(separator: "; ") + "."
                let words = (person.map { MeetingBrief.greet($0) + ", a" } ?? "A") + " correction to what I sent \(ThingStory.day(t.at)): " + fixed
                p.draft = words
                p.main = .init(first.isEmpty ? "Open the correction" : "Open message to \(first)") { [weak self] in self?.write(Tell(who: person ?? t.to, project: "", words: words, subject: "Correction: \(o.title)")) }
            }
            return p
        }
        let old = stale(f.text, since: f.at)
        p.main = .init(first.isEmpty ? "Open the email" : "Open email to \(first)") { mail(false) }
        p.small = [.init("Email it to me") { mail(true) }, .init("I sent this", sent)]
        if old.isEmpty {
            p.head = first.isEmpty ? "Ready to send" : "Ready for \(first)"
            p.stand = "Written \(MoveWords.ago(f.at, now: now)). No date in it has changed since."
        } else {
            p.head = old.count == 1 ? "Settle one thing first" : "Settle \(old.count) things first"
            p.stand = "Changed since I wrote it \(MoveWords.ago(f.at, now: now)). Tell me which day goes in, and I\u{2019}ll fix it."
            p.parts = [.init(title: "Not right any more", lines: lines(old, "Changed after I wrote it"))]
        }
        return p
    }


    /// Lines of a report whose day changed after it was written or sent. Worked out from the dates kept here.
    func stale(_ text: String, since: Date, projects: [ProjectStatus]? = nil) -> [(title: String, was: Date, now: Date, who: String?)] {
        var out: [(title: String, was: Date, now: Date, who: String?)] = []
        for page in projects ?? followedPages {
            for i in page.items where i.kind == .milestone && !i.closed {
                guard let d = threads.date(of: .line(i.id)), let day = d.day else { continue }
                let title = ProjectLine.title(i.text)
                guard let was = d.before.filter({ $0.until > since }).compactMap(\.day).first(where: { w in !Calendar.current.isDate(w, inSameDayAs: day) && MoveWords.says(w, in: text) }), MoveWords.names(title, in: text), !MoveWords.says(day, in: text) else { continue }
                out.append((title, was, day, d.said?.who))
            }
        }
        return out
    }
}

extension MoveWords {
    /// "January 21" or "Jan 21", not as part of "January 210".
    static func says(_ d: Date, in text: String) -> Bool {
        [ThingStory.day(d), ThingStory.short(d)].contains { w in text.range(of: "\\b\(NSRegularExpression.escapedPattern(for: w))(?![0-9])", options: [.regularExpression, .caseInsensitive]) != nil }
    }
    /// Most of a date's own words are in the text.
    static func names(_ title: String, in text: String) -> Bool {
        let w = GapMatch.words(title), t = GapMatch.words(text)
        return !w.isEmpty && Double(w.intersection(t).count) / Double(w.count) >= 0.66
    }
}

extension String {
    var capitalizedFirst: String { String(self.prefix(1)).uppercased() + String(self.dropFirst()) }
}
