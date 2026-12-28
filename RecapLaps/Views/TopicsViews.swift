import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#endif

/// A topic name, for opening its thread in a sheet.
struct TopicRef: Identifiable { let name: String; var id: String { name } }

/// The brief's topic tags. Tap one to see everything said on that topic. From 0.4.
struct TopicChips: View {
    let topics: [String]
    var backTo: String?
    let open: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let backTo {
                Text("Back to \(backTo)")
                    .font(Theme.caption.weight(.semibold))
                    .foregroundStyle(Theme.accentText)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { chips }
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 6) { chips } }
            }
        }
    }

    private var chips: some View {
        ForEach(topics, id: \.self) { t in
            Button { open(t) } label: {
                Text(t)
                    .font(Theme.caption.weight(.semibold))
                    .foregroundStyle(Theme.accentText)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 30)
                    .background(Capsule().fill(Theme.line.opacity(0.16)))
                    .contentShape(Rectangle())
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Topic: \(t)")
            .accessibilityHint("Shows everything said on this topic.")
        }
    }
}

/// "Photo 2 (sprint board): …" lines under a brief.
struct PhotoLines: View {
    let notes: [BriefData.PhotoNote]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(notes, id: \.number) { n in
                Label {
                    Text("Photo \(n.number) (\(n.name))\(n.about.isEmpty ? "" : ": \(n.about)")")
                } icon: {
                    Image(systemName: "photo")
                }
                .font(Theme.caption)
                .foregroundStyle(Theme.inkSecondary)
            }
        }
    }
}

/// Every question Claude suggested in this meeting, grouped by topic, the latest topic first. One tap marks a
/// question asked; Send to notes puts it with the next brief, which checks whether it got answered. From 0.4.
struct QuestionsView: View {
    @ObservedObject var session: MeetingSession
    @Environment(\.dismiss) private var dismiss
    @State private var sent: Set<String> = []
    @State private var showAnswered = false

    private var groups: [MeetingTopics.Group] { MeetingTopics.questions(session.meeting) }

    var body: some View {
        NavigationStack {
            List {
                if groups.isEmpty && session.projectGaps.isEmpty {
                    Text("Questions appear here as Claude writes briefs. Tap Brief me to get the first ones.")
                        .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
                ForEach(groups) { g in
                    let shown = g.questions.filter { showAnswered || $0.answeredAt == nil }
                    if !shown.isEmpty {
                        Section {
                            ForEach(shown) { q in row(q) }
                        } header: {
                            Text(g.cameBackAt.map { "\(g.topic) · back at \(clock($0))" } ?? g.topic)
                        }
                    }
                }
                ForEach(session.projectGaps, id: \.project) { pg in
                    Section {
                        ForEach(pg.gaps, id: \.self) { g in
                            row(MeetingTopics.Question(text: g, asked: (session.meeting.askedQuestions ?? []).contains(g)))
                        }
                    } header: {
                        Text("For the \(pg.project) status report")
                    }
                }
                if groups.contains(where: { $0.questions.contains { $0.answeredAt != nil } }) {
                    Section {
                        Toggle("Show answered questions", isOn: $showAnswered)
                    }
                }
            }
            .navigationTitle("My questions")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    @ViewBuilder
    private func row(_ q: MeetingTopics.Question) -> some View {
        if let at = q.answeredAt {
            Label("\(q.text) Answered at \(clock(at)).", systemImage: "checkmark.circle")
                .font(Theme.callout)
                .foregroundStyle(Theme.inkSecondary)
        } else {
            HStack(alignment: .top, spacing: 10) {
                Button { session.setAsked(q.text, !q.asked) } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: q.asked ? "checkmark.square.fill" : "square")
                            .font(Theme.iconLarge)
                            .foregroundStyle(Theme.accentText)
                        Text(q.text)
                            .font(Theme.body)
                            .foregroundStyle(q.asked ? Theme.inkSecondary : Theme.ink)
                            .strikethrough(q.asked)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(q.text)
                .accessibilityValue(q.asked ? "Asked" : "Not asked")
                .accessibilityHint(q.asked ? "Marks it not asked." : "Marks it asked.")
                Button {
                    session.addNote(q.text)
                    sent.insert(q.id)
                } label: {
                    Image(systemName: sent.contains(q.id) ? "checkmark" : "text.badge.plus")
                        .foregroundStyle(Theme.accentText)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .disabled(sent.contains(q.id))
                .accessibilityLabel(sent.contains(q.id) ? "Sent to notes" : "Send to notes")
            }
            .accessibilityElement(children: .contain)
        }
    }

    private func clock(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
}

/// Everything on one topic, in time order: briefs and photos. From 0.4.
struct TopicThreadView: View {
    let meeting: Meeting
    let topic: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                let entries = MeetingTopics.thread(meeting, topic: topic)
                if entries.isEmpty {
                    Text("Nothing else on this topic yet.").foregroundStyle(Theme.inkSecondary)
                }
                ForEach(entries) { e in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(e.at.formatted(date: .omitted, time: .shortened)) · \(e.title)")
                            .font(Theme.caption.weight(.semibold))
                            .foregroundStyle(Theme.accentText)
                        if let id = e.photoID { PhotoThumb(id: id) }
                        if !e.text.isEmpty { Text(e.text).font(Theme.callout).foregroundStyle(Theme.ink) }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                }
            }
            .navigationTitle(topic)
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// A photo from this device, or a note that it's on another device.
struct PhotoThumb: View {
    let id: UUID

    var body: some View {
        if let data = PhotoStore.jpeg(id), let image = Self.image(data) {
            image
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 220)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small))
                .accessibilityHidden(true)
        } else {
            Label("The picture is on the device that took it.", systemImage: "photo")
                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
    }

    static func image(_ data: Data) -> Image? {
        #if os(iOS)
        return UIImage(data: data).map { Image(uiImage: $0) }
        #else
        return NSImage(data: data).map { Image(nsImage: $0) }
        #endif
    }
}

/// The Photo button beside "Hearing": the camera on iPhone and iPad, the photo library on Mac (and where there's
/// no camera). The photo goes with the next brief. From 0.4.
struct PhotoButton: View {
    let add: (Data) -> Bool
    let waiting: Int
    @State private var showCamera = false
    @State private var item: PhotosPickerItem?
    @State private var failed = false

    var body: some View {
        Group {
            if Self.hasCamera {
                #if os(iOS)
                Button { showCamera = true } label: { face }
                    .buttonStyle(.plain)
                    .fullScreenCover(isPresented: $showCamera) {
                        CameraPicker { data in if !add(data) { failed = true } }
                            .ignoresSafeArea()
                    }
                #endif
            } else {
                PhotosPicker(selection: $item, matching: .images) { face }
                    .buttonStyle(.plain)
                    .onChange(of: item) { _, new in
                        guard let new else { return }
                        Task {
                            if let data = try? await new.loadTransferable(type: Data.self) { failed = !add(data) }
                            item = nil
                        }
                    }
            }
        }
        .accessibilityLabel(Self.hasCamera ? "Take a photo" : "Add a photo")
        .accessibilityValue(waiting == 0 ? "" : "\(waiting) waiting for the next brief")
        .accessibilityHint("Claude sees it with the next brief.")
        .alert("That picture couldn't be read.", isPresented: $failed) { Button("OK", role: .cancel) {} }
    }

    private var face: some View {
        VStack(spacing: 2) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "camera").font(Theme.iconLarge)
                if waiting > 0 {
                    Text("\(waiting)")
                        .font(Theme.caption2.weight(.bold))
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 5)
                        .background(Capsule().fill(Theme.accent))
                        .offset(x: 10, y: -6)
                }
            }
            Text("Photo").font(Theme.caption2)
        }
        .foregroundStyle(Theme.accentText)
        .frame(width: 64)
        .frame(maxHeight: .infinity)
        .frame(minHeight: 44)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
        .contentShape(Rectangle())
    }

    static var hasCamera: Bool {
        #if os(iOS)
        return UIImagePickerController.isSourceTypeAvailable(.camera)
        #else
        return false
        #endif
    }
}

/// Add during a meeting (0.9.2): take a photo, choose a photo, or choose a file (PDF, picture or plain text).
/// Recording carries on. On iPad and Mac a file can also be dropped on the meeting (see `fileDrop`).
enum AddKind { case camera, photo, file }

/// Take a photo, choose one, or choose a file: in the Add button and in the live screen's menu (0.31).
struct AddChoices: View {
    @Binding var adding: AddKind?
    var body: some View {
        if PhotoButton.hasCamera { Button { adding = .camera } label: { Label("Take photo", systemImage: "camera") } }
        Button { adding = .photo } label: { Label("Choose photo", systemImage: "photo") }
        Button { adding = .file } label: { Label("Choose file", systemImage: "doc") }
    }
}

extension View {
    func adding(_ kind: Binding<AddKind?>, photo: @escaping (Data) -> Bool, file: @escaping (String, String, Data) -> Bool) -> some View {
        modifier(AddPickers(kind: kind, addPhoto: photo, addFile: file))
    }
}

private struct AddPickers: ViewModifier {
    @Binding var kind: AddKind?
    let addPhoto: (Data) -> Bool
    let addFile: (String, String, Data) -> Bool
    @State private var item: PhotosPickerItem?
    @State private var failed = false

    private func on(_ k: AddKind) -> Binding<Bool> { Binding(get: { kind == k }, set: { if !$0, kind == k { kind = nil } }) }

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .fullScreenCover(isPresented: on(.camera)) { CameraPicker { data in if !addPhoto(data) { failed = true } }.ignoresSafeArea() }
            #endif
            .photosPicker(isPresented: on(.photo), selection: $item, matching: .images)
            .onChange(of: item) { _, new in
                guard let new else { return }
                Task {
                    if let data = try? await new.loadTransferable(type: Data.self) { failed = !addPhoto(data) }
                    item = nil
                }
            }
            .fileImporter(isPresented: on(.file), allowedContentTypes: [.pdf, .image, .plainText, .text]) { result in
                guard case .success(let url) = result else { return }
                failed = !AddButton.read(url, into: addFile)
            }
            .alert("That couldn't be added. PDFs, pictures and plain text work; save Word or PowerPoint as PDF.", isPresented: $failed) { Button("OK", role: .cancel) {} }
    }
}

struct AddButton: View {
    let addPhoto: (Data) -> Bool
    let addFile: (String, String, Data) -> Bool
    let waiting: Int
    /// Shown as an ordinary button with these words instead of the meeting's tile (0.10, the org chart).
    var words: String? = nil
    @State private var adding: AddKind?

    var body: some View {
        Menu { AddChoices(adding: $adding) } label: { if let words { Text(words).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) } else { face } }
            .accessibilityLabel(words ?? "Add a photo or file")
            .accessibilityValue(waiting == 0 ? "" : "\(waiting) waiting for the next brief")
            .accessibilityHint(words == nil ? "Claude sees it with the next brief. Recording carries on." : "")
            .adding($adding, photo: addPhoto, file: addFile)
    }

    /// Reads a chosen or dropped file and hands it on.
    static func read(_ url: URL, into add: (String, String, Data) -> Bool) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return false }
        let type = UTType(filenameExtension: url.pathExtension)?.identifier ?? url.pathExtension
        return add(url.lastPathComponent, type, data)
    }

    private var face: some View {
        VStack(spacing: 2) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "plus.viewfinder").font(Theme.iconLarge)
                if waiting > 0 {
                    Text("\(waiting)")
                        .font(Theme.caption2.weight(.bold))
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 5)
                        .background(Capsule().fill(Theme.accent))
                        .offset(x: 10, y: -6)
                }
            }
            Text("Add").font(Theme.caption2)
        }
        .foregroundStyle(Theme.accentText)
        .frame(width: 64)
        .frame(maxHeight: .infinity)
        .frame(minHeight: 44)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
        .contentShape(Rectangle())
    }
}

extension View {
    /// Files dropped on the meeting (iPad and Mac) are added like chosen ones (0.9.2).
    func fileDrop(_ add: @escaping (String, String, Data) -> Bool) -> some View {
        dropDestination(for: URL.self) { urls, _ in
            var any = false
            for u in urls where AddButton.read(u, into: add) { any = true }
            return any
        }
    }
}

#if os(iOS)
/// The system camera. Returns the photo as JPEG data.
struct CameraPicker: UIViewControllerRepresentable {
    let done: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.9) {
                parent.done(data)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
#endif

/// Ask Claude about the meeting so far while it keeps recording. One-tap questions or type one; optionally bring in
/// past meetings on the same topics. The answer shows in the brief area as "You asked". From 0.4.
struct AskSheet: View {
    @ObservedObject var session: MeetingSession
    /// Words selected in a brief (0.28).
    var quote: AskQuote? = nil
    let onSent: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @AppStorage("askIncludesPast") private var includePast = true
    @FocusState private var typing: Bool
    /// Follow up the last answer (0.8.5): on when the last question was asked in the past 10 minutes.
    @State private var followUp = false

    private var lastAnswered: LiveAsk? { (session.meeting.liveAsks ?? []).last { $0.answer != nil } }

    static let quick = ["What are they talking about right now?", "What should I ask right now?",
                        "Who owns this?", "What has been decided so far?"]

    private var related: [Meeting] { session.relatedPast() }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Still recording. Claude reads everything up to now.", systemImage: "waveform")
                        .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    if let last = lastAnswered {
                        Toggle(isOn: $followUp) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Follow up on your last question").font(Theme.callout)
                                Text("For a question you type.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                                Text("\u{201C}\(last.question)\u{201D}").font(Theme.caption).foregroundStyle(Theme.inkSecondary).lineLimit(2)
                            }
                        }
                        .tint(Theme.switchOn)
                        .padding(.top, 4)
                    }
                    Text("ONE TAP").sectionLabel().padding(.top, 4)
                    if let quote { QuoteCard(quote: quote) { dismiss() } }
                    ForEach(quote == nil ? Self.quick : AskQuote.ideas, id: \.self) { q in
                        Button { send(q, typed: false) } label: {
                            Text(q).font(Theme.body.weight(.medium)).foregroundStyle(Theme.ink)
                                .multilineTextAlignment(.leading)
                                .padding(.horizontal, 14).padding(.vertical, 12)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).stroke(Theme.hairline, lineWidth: 0.5))
                        }
                        .buttonStyle(.plain)
                    }
                    Toggle(isOn: $includePast) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Include past meetings on these topics").font(Theme.callout)
                            Text(related.isEmpty ? "None found yet." :
                                    related.prefix(3).map(\.title).joined(separator: ", ") + (related.count > 3 ? " and more" : ""))
                                .font(Theme.caption).foregroundStyle(Theme.inkSecondary).lineLimit(2)
                        }
                    }
                    .tint(Theme.switchOn)
                    .padding(.top, 6)
                }
                .padding(16)
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 8) {
                    TextField("Or type a question", text: $text, axis: .vertical)
                        .lineLimit(1...3)
                        .focused($typing)
                        .submitLabel(.send)
                        .onSubmit { send(text) }
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                    Button { send(text) } label: {
                        Image(systemName: "arrow.up")
                            .font(Theme.iconLarge)
                            .foregroundStyle(Theme.onAccent)
                            .frame(width: 48, height: 48)
                            .background(Circle().fill(Theme.accent)).platinumRailCircle()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ask")
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(Theme.surface)
            }
            .navigationTitle("Ask about this meeting")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .presentationDetents([.large])
        .onAppear {
            if let last = lastAnswered, Date().timeIntervalSince(last.askedAt) < 600 { followUp = true }
        }
    }

    /// One-tap questions stand alone; only a typed question follows up (Fable, 0.8.5).
    private func send(_ q: String, typed: Bool = true) {
        let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { typing = true; return }
        session.ask(quote.map { $0.with(t) } ?? t, includePast: includePast && !related.isEmpty, followUpOf: followUp && typed ? lastAnswered?.id : nil)
        onSent()
        dismiss()
    }
}
