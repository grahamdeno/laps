import Foundation

/// The one pick Today and Projects share (0.56), on the store. What the user does with it is kept as it is for Today's other matters.
@MainActor
extension MeetingStore {
    struct Pushing { var top: Stuck?; var matter: Matter?; var beat: [Stuck] = []; var waiting: [(stuck: Stuck, who: String, since: Date)] = [] }

    /// What Today's own reading holds, without the pick.
    func ownMatters(_ now: Date = Date()) -> [Matter] {
        once("ownMatters") { DayRules.live(dayRun, marks: work.matters, today: TodayLog.day(now), now: now, open: { self.isOpen($0) && !self.isHanded($0, now: now) }) }
    }

    func pushing(_ now: Date = Date()) -> Pushing { once("pushing") { workOutPushing(now) } }

    private func workOutPushing(_ now: Date) -> Pushing {
        let mine = ownMatters(now), run = dayRun?.matters ?? []
        func about(_ s: Stuck, _ m: Matter) -> Bool { m.id == s.id || m.refs.contains { $0.id == s.itemID.uuidString } }
        var out = Pushing(), open: [Stuck] = []
        for p in followedPages {
            for var s in Push.stuck(p, work(for: p.name), place: place(of: p.name), now: now) {
                s.yours = s.holder.map { self.isMe($0) } ?? false
                let ids = Set([s.id] + run.filter { about(s, $0) }.map(\.id))
                guard let k = work.matters.filter({ ids.contains($0.id) }).max(by: { $0.at < $1.at }) else { open.append(s); continue }
                let again = s.heard > k.at
                if k.isAway(TodayLog.day(now), now) { continue }
                switch k.state {
                case "dropped": if again { open.append(s) }
                case "done":
                    // Written to: theirs until two working days have gone by without an answer.
                    if let who = k.told.last {
                        if BackPlan.workday(k.at, 2, .current) > now { out.waiting.append((s, who, k.at)) } else { open.append(s) }
                    } else if again || now.timeIntervalSince(k.at) > 7 * 86_400 { open.append(s) }
                default: open.append(s)
                }
            }
        }
        let list = Push.ranked(open, needed: { s in mine.contains { about(s, $0) } }, now: now)
        guard let top = list.first else { return out }
        out.top = top
        out.beat = Array(list.dropFirst())
        out.matter = mine.first { about(top, $0) } ?? Push.matter(top, could: whoCanAnswer(OpenQuestion(text: top.title, projects: [top.project], meetingID: nil, area: project(named: top.project)?.items.first { $0.id == top.itemID }?.area)).map(\.name).first { !self.isMe($0) }, now: now)
        return out
    }

    /// A matter by its id, the shared pick too.
    func matter(_ id: String) -> Matter? {
        if let m = dayRun?.matters.first(where: { $0.id == id }) { return m }
        return pushing().matter.flatMap { $0.id == id ? $0 : nil }
    }

    /// When nothing is surely stuck: the one link only the user can confirm.
    func maybeStuck(_ now: Date = Date()) -> MaybeStuck? {
        for p in followedPages {
            let w = work(for: p.name)
            for x in w.toCheck {
                guard let a = w.step(x.from), let b = w.step(x.to), a.state == .late || a.who == nil else { continue }
                return MaybeStuck(project: p.name, from: x.from, to: x.to, title: a.title, waits: b.title, who: ([a.who].compactMap { $0 } + whoCanAnswer(OpenQuestion(text: a.title, projects: [p.name], meetingID: nil, area: a.area)).map(\.name)).first { !self.isMe($0) })
            }
        }
        return nil
    }

    func stand(_ p: ProjectStatus, now: Date = Date()) -> ProjectStand {
        once("stand|" + p.id) {
            let all = pushing(now), mine = ([all.top].compactMap { $0 } + all.beat).first { $0.project == p.name }
            return ProjectStand.make(p, stuck: mine, asked: mine == nil ? all.waiting.first { $0.stuck.project == p.name }.map { MeetingBrief.first($0.who) } : nil,
                                     last: projectMeetings(p.name).first?.startedAt ?? p.lastMeetingDate, signals: statusSignals(p), now: now)
        }
    }

    /// Not heard from in a while isn't "On track" (0.77.1), unless the user said so. The same on its tile and in the sidebar (0.85).
    func levelShown(_ p: ProjectStatus) -> ProjectStatus.Level { p.level == .onTrack && p.levelSetByUser != true && stand(p).mark == .unknown ? .unknown : p.level }

    /// One true line to say about a project: the AI's while nothing has changed since, else where it stands.
    func sayLine(_ p: ProjectStatus) -> String {
        let now = stand(p)
        // Never "On track" out loud beside a page that says it's stuck or late (0.73): what's known on the device wins, and says that the two differ.
        let differs = now.mark == .warn && p.level == .onTrack
        if !differs, let r = dayRun, p.updatedAt <= r.madeAt, let t = r.say.first(where: { $0.project == p.name })?.text { return MeetingBrief.ended(t) }
        let s = MeetingBrief.ended(differs ? "Marked on track, but \(Tell.lower(now.text))" : now.text), all = pushing()
        guard let k = ([all.top].compactMap { $0 } + all.beat).first(where: { $0.project == p.name }) else { return s }
        return s + " " + Push.why(k, now: Date())
    }
}
