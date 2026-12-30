import SwiftUI
#if os(iOS)
import PencilKit
import UIKit

/// Where a note is written on iPad (0.33): the whole empty space under the notes takes Apple Pencil, and Apple turns the writing into text. Lifting the Pencil for a moment
/// adds the note; typed, Return does. The recognition is the system's own and stays on the iPad.
struct WriteBox: UIViewRepresentable {
    @Binding var text: String
    /// Counts up when a tap anywhere on the notes should start typing (0.63).
    var start = 0
    var typing: (Bool) -> Void = { _ in }
    let add: () -> Void

    func makeCoordinator() -> Hand { Hand(self) }

    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.delegate = context.coordinator
        v.backgroundColor = .clear
        v.isScrollEnabled = false
        v.textContainerInset = .zero
        v.textContainer.lineFragmentPadding = 0
        v.font = Platform.noteFont()
        v.adjustsFontForContentSizeCategory = true
        v.textColor = UIColor(Theme.ink)
        v.tintColor = UIColor(Theme.link)
        v.returnKeyType = .done
        v.accessibilityLabel = "New note"
        v.accessibilityHint = "Write with Apple Pencil, or type and press Return"
        v.addInteraction(UIScribbleInteraction(delegate: context.coordinator))
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        context.coordinator.box = self
        if v.text != text { v.text = text }
        if context.coordinator.started != start {
            context.coordinator.started = start
            // After this update: becoming first responder inside it changes the page again.
            DispatchQueue.main.async { v.becomeFirstResponder() }
        }
    }

    func sizeThatFits(_ size: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let w = size.width, w.isFinite else { return nil }
        let own = uiView.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude)).height
        return CGSize(width: w, height: max(own, size.height.map { $0.isFinite ? $0 : 0 } ?? 0))
    }

    final class Hand: NSObject, UITextViewDelegate, UIScribbleInteractionDelegate {
        var box: WriteBox
        var started: Int
        private var waiting: Task<Void, Never>?
        init(_ box: WriteBox) { self.box = box; started = box.start }

        func textViewDidBeginEditing(_ v: UITextView) { box.typing(true) }
        func textViewDidEndEditing(_ v: UITextView) { box.typing(false) }

        func textViewDidChange(_ v: UITextView) { box.text = v.text }

        func textView(_ v: UITextView, shouldChangeTextIn range: NSRange, replacementText t: String) -> Bool {
            waiting?.cancel()
            guard t == "\n" else { return true }
            box.add()
            return false
        }

        func scribbleInteractionWillBeginWriting(_ i: UIScribbleInteraction) { waiting?.cancel() }

        /// Two seconds without the Pencil is the end of a note; writing again before that goes on with it.
        func scribbleInteractionDidFinishWriting(_ i: UIScribbleInteraction) {
            waiting?.cancel()
            waiting = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { return }
                self?.box.add()
            }
        }
    }
}

/// A page to draw on during a meeting (0.33). What's drawn goes with the next brief and is kept with the meeting, exactly like a photo.
struct SketchPage: View {
    let add: (Data) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var canvas = PKCanvasView()
    @State private var pen = Pen.white
    @State private var empty = true
    @State private var dropping = false
    @State private var failed = false

    enum Pen { case white, pink, eraser }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                BigTitle("Sketch", wide: true)
                Spacer()
                Button("Cancel") { if empty { dismiss() } else { dropping = true } }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                Button("Add") { if let d = picture(), add(d) { dismiss() } else { failed = true } }.buttonStyle(SmallButtonStyle(primary: true, compact: true)).disabled(empty)
            }
            Canvas(view: canvas, pen: pen, empty: $empty)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                .accessibilityLabel("Drawing area")
            HStack(spacing: 12) {
                Text("Goes with your next brief, like a photo. The meeting is still recording.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                Spacer()
                ink(.white, Theme.onButtonAlways, "White pen"); ink(.pink, Theme.pink, "Pink pen")
                Button("Eraser") { pen = pen == .eraser ? .white : .eraser }.buttonStyle(SmallButtonStyle(primary: pen == .eraser, compact: true)).accessibilityAddTraits(pen == .eraser ? .isSelected : [])
                Button("Undo") { canvas.undoManager?.undo() }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).disabled(empty)
            }
        }
        .padding(.horizontal, 44).padding(.vertical, 32)
        .screenBackground()
        .environment(\.colorScheme, .dark)
        .interactiveDismissDisabled(!empty)
        .confirmationDialog("Throw away this sketch?", isPresented: $dropping, titleVisibility: .visible) { Button("Throw it away", role: .destructive) { dismiss() } }
        .alert("The sketch couldn\u{2019}t be added.", isPresented: $failed) { Button("OK", role: .cancel) {} }
    }

    private func ink(_ p: Pen, _ color: Color, _ name: String) -> some View {
        Button { pen = p } label: {
            Circle().fill(color).frame(width: 28, height: 28)
                .overlay(Circle().strokeBorder(pen == p ? Theme.link : Color.clear, lineWidth: 3).padding(-6))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(pen == p ? .isSelected : [])
    }

    /// The whole page as a picture, on its own dark ground.
    private func picture() -> Data? {
        let r = canvas.bounds
        guard r.width > 0, r.height > 0 else { return nil }
        let ground = UIColor(Theme.surface).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        var lines = UIImage()
        // PencilKit swaps light and dark inks to suit the screen; drawn as light, each ink is the color it was given.
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent { lines = canvas.drawing.image(from: r, scale: 2) }
        return UIGraphicsImageRenderer(size: r.size).jpegData(withCompressionQuality: 0.9) { c in
            ground.setFill(); c.fill(CGRect(origin: .zero, size: r.size))
            lines.draw(in: CGRect(origin: .zero, size: r.size))
        }
    }

    private struct Canvas: UIViewRepresentable {
        let view: PKCanvasView
        let pen: Pen
        @Binding var empty: Bool
        func makeCoordinator() -> Watch { Watch(self) }
        func makeUIView(context: Context) -> PKCanvasView {
            view.delegate = context.coordinator
            view.backgroundColor = .clear
            view.isOpaque = false
            view.overrideUserInterfaceStyle = .light
            // A finger draws too, for anyone without a Pencil.
            view.drawingPolicy = .anyInput
            return view
        }
        func updateUIView(_ v: PKCanvasView, context: Context) {
            context.coordinator.canvas = self
            let dark = UITraitCollection(userInterfaceStyle: .dark)
            switch pen {
            case .white: v.tool = PKInkingTool(.pen, color: UIColor(Theme.onButtonAlways), width: 4)
            case .pink: v.tool = PKInkingTool(.pen, color: UIColor(Theme.pink).resolvedColor(with: dark), width: 4)
            case .eraser: v.tool = PKEraserTool(.vector)
            }
        }
        final class Watch: NSObject, PKCanvasViewDelegate {
            var canvas: Canvas
            init(_ c: Canvas) { canvas = c }
            func canvasViewDrawingDidChange(_ v: PKCanvasView) {
                let now = v.drawing.strokes.isEmpty
                DispatchQueue.main.async { if self.canvas.empty != now { self.canvas.empty = now } }
            }
        }
    }
}
#endif

/// "YOUR NOTES" with Sketch beside it on iPad (0.33).
struct NotesHead: View {
    let addSketch: (Data) -> Bool
    @State private var drawing = Demo.isOn && Demo.screen == "p-sketch"
    var body: some View {
        HStack {
            PicLabel("YOUR NOTES")
            Spacer()
            #if os(iOS)
            Button("Sketch") { drawing = true }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize()
                .fullScreenCover(isPresented: $drawing) { SketchPage(add: addSketch) }
            #endif
        }
    }
}
