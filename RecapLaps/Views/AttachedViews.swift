import QuickLook
import SwiftUI

/// What was sent with a message, over its words: a photo as a picture, a file by name. Tap to see it whole.
struct AttachedRow: View {
    let list: [TurnAttachment]
    @State private var showing: URL?
    @State private var away = false

    private var photos: [TurnAttachment] { list.filter(\.isPhoto) }
    private var files: [TurnAttachment] { list.filter { !$0.isPhoto } }
    private static func side(_ n: Int) -> CGSize { n == 1 ? CGSize(width: 190, height: 236) : CGSize(width: 96, height: 120) }

    /// How tall it is, so the words can go to the top with only its edge showing.
    static func height(_ list: [TurnAttachment]) -> CGFloat {
        guard !list.isEmpty else { return 0 }
        let n = list.filter(\.isPhoto).count, f = list.count - n
        let rows = n == 0 ? 0 : n == 1 ? 1 : (n + 2) / 3
        return CGFloat(rows) * (side(n).height + 8) + CGFloat(f) * 56
    }

    var body: some View {
        let s = Self.side(photos.count)
        VStack(alignment: .trailing, spacing: 8) {
            ForEach(0..<((photos.count + 2) / 3), id: \.self) { r in
                HStack(spacing: 8) {
                    ForEach(photos.dropFirst(r * 3).prefix(3)) { a in
                        Button { open(a) } label: {
                            Group {
                                if let d = TalkFiles.data(a), let image = PhotoThumb.image(d) { image.resizable().scaledToFill() }
                                else { Image(systemName: "icloud.and.arrow.down").font(Theme.iconLarge).foregroundStyle(Theme.inkSecondary) }
                            }
                            .frame(width: s.width, height: s.height).background(Theme.surfaceRaised)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel("The photo you sent").accessibilityHint("Shows it whole")
                    }
                }
            }
            ForEach(files) { a in
                Button { open(a) } label: {
                    HStack(spacing: 9) { Image(systemName: a.kind == "pdf" ? "doc.richtext" : "doc.text").foregroundStyle(Theme.link); Text(a.name.isEmpty ? "File" : a.name).font(Theme.Pic.sub).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle) }
                        .padding(.horizontal, 14).frame(height: 48).background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("The file you sent, \(a.name)").accessibilityHint("Opens it")
            }
            if away { Text("It\u{2019}s still coming from iCloud. Try again in a moment.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .quickLookPreview($showing)
    }

    private func open(_ a: TurnAttachment) { showing = TalkFiles.view(a); away = showing == nil }
}

/// What's in the box, waiting to go with the words.
struct AttachTray: View {
    @Binding var tray: [GiveDraft]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(tray) { d in
                    ZStack(alignment: .topTrailing) {
                        Group {
                            if let p = d.photos.first, let image = PhotoThumb.image(p) { image.resizable().scaledToFill().frame(width: 76, height: 92) }
                            else {
                                VStack(alignment: .leading, spacing: 6) {
                                    Image(systemName: d.kind.symbol).foregroundStyle(Theme.link)
                                    Text(d.trayName).font(Theme.caption).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                                }
                                .padding(10).frame(width: 128, height: 76, alignment: .topLeading).background(Theme.surfaceRaised)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
                        .padding(.top, 10).padding(.trailing, 10)
                        Button { withAnimation(.snappy) { tray.removeAll { $0.id == d.id } } } label: {
                            Image(systemName: "xmark").font(Theme.caption.weight(.bold)).foregroundStyle(Theme.ground).frame(width: 24, height: 24).background(Circle().fill(Theme.ink)).frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).offset(x: 8, y: -8).accessibilityLabel("Take out \(d.trayName)")
                    }
                }
            }
            .padding(.leading, 14).padding(.top, 8).padding(.trailing, 14)
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Goes with your message")
    }
}

/// The pickers, the drop and what went wrong, for a conversation's box.
struct AttachHost: ViewModifier {
    @Binding var picking: AddKind?
    @Binding var problem: String?
    @Binding var over: Bool
    let photo: (Data) -> Bool
    let file: (String, String, Data) -> Bool
    let drop: ([NSItemProvider]) -> Bool
    let drops: Bool

    private var canDrop: Bool {
        #if os(iOS)
        return drops && UIDevice.current.userInterfaceIdiom != .phone
        #else
        return drops
        #endif
    }

    func body(content: Content) -> some View {
        content
            .adding($picking, photo: photo, file: file, email: true)
            .modifier(GiveDrop(on: canDrop, types: GiveHost.types, over: $over, take: drop))
            .overlay {
                if over {
                    VStack(spacing: 8) {
                        Image(systemName: "paperclip").font(Theme.iconLarge).foregroundStyle(Theme.link)
                        Text("Drop it here").font(Theme.Pic.item).foregroundStyle(Theme.ink)
                        Text("It goes with your message").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.ground.opacity(0.94)).allowsHitTesting(false).accessibilityElement(children: .combine)
                }
            }
            .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK", role: .cancel) {} }
    }
}
