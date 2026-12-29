import CryptoKit
import ImageIO
import SwiftUI

/// People's photos (0.52, approved 2026-12-29): one small picture each, beside the meetings, so they reach the user's other devices through their
/// own iCloud. Never sent to the AI, Google Drive or anywhere else. The file's name is made from the person's name, not the name itself.
@MainActor final class PersonPhotos: ObservableObject {
    static let shared = PersonPhotos()
    @Published private(set) var version = 0
    private var have: Set<String> = []
    /// Counts what was written, so a look at the folder that began before a photo was added doesn't lose it.
    private var writes = 0
    private var images: [String: Image] = [:]
    /// The people list, so "Kim P." or "Kim" finds Kim Park.
    private var people: [Person] = []
    private var keys: [String: String] = [:]

    nonisolated static func file(_ name: String) -> String {
        "person-" + SHA256.hash(data: Data(PersonName.key(name).utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() + ".jpg"
    }

    /// Looks at which photos are here. After the meetings load, and when the folder changes.
    func refresh(_ people: [Person]) {
        self.people = people
        keys = [:]
        let dir = PhotoStore.directory, began = writes
        Task.detached(priority: .utility) {
            let all = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
            for n in all where n.hasPrefix(".person-") && n.hasSuffix(".icloud") {
                try? FileManager.default.startDownloadingUbiquitousItem(at: dir.appendingPathComponent(String(n.dropFirst().dropLast(".icloud".count))))
            }
            let found = Set(all.filter { $0.hasPrefix("person-") })
            await MainActor.run {
                let p = PersonPhotos.shared
                guard p.writes == began else { p.refresh(p.people); return }
                guard p.have != found else { return }
                p.have = found
                p.images = p.images.filter { found.contains($0.key) }
                p.version += 1
            }
        }
    }

    private func key(_ name: String) -> String {
        if let k = keys[name] { return k }
        var full = name == "Me" || name == VoiceLabel.you ? AppSettings.userName : name
        if !full.contains(" ") || full.hasSuffix(".") { full = MeetingFocus.matchPerson(full, people: people)?.name ?? full }
        let k = Self.file(full)
        keys[name] = k
        return k
    }

    func image(_ name: String) -> Image? {
        guard !have.isEmpty else { return nil }
        let k = key(name)
        guard have.contains(k) else { return nil }
        if let i = images[k] { return i }
        guard let d = try? Data(contentsOf: PhotoStore.directory.appendingPathComponent(k)), let i = PhotoThumb.image(d) else { return nil }
        images[k] = i
        return i
    }

    func has(_ name: String) -> Bool { have.contains(key(name)) }
    private func data(_ name: String) -> Data? { try? Data(contentsOf: PhotoStore.directory.appendingPathComponent(key(name))) }

    /// Sets or takes away someone's photo, with Undo. False when it isn't a picture.
    @discardableResult func set(_ picture: Data?, for name: String, label: String? = nil) -> Bool {
        let before = data(name)
        var small: Data?
        if let picture { guard let s = Self.small(picture) else { return false }; small = s }
        guard small != nil || before != nil else { return true }
        write(small, key(name))
        let k = key(name)
        UndoCenter.shared.record(label ?? (small == nil ? "Took away \(name)'s photo" : "Changed \(name)'s photo")) { PersonPhotos.shared.write(before, k) }
        return true
    }

    /// The photo goes along when a name is corrected.
    func rename(_ from: String, to: String) {
        guard key(from) != key(to), let d = data(from), !has(to) else { return }
        let a = key(from), b = key(to)
        write(d, b); write(nil, a)
        UndoCenter.shared.record("\(from) is \(to)") { PersonPhotos.shared.write(d, a); PersonPhotos.shared.write(nil, b) }
    }

    private func write(_ d: Data?, _ file: String) {
        writes += 1
        let url = PhotoStore.directory.appendingPathComponent(file)
        if let d {
            guard (try? d.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { return }
            have.insert(file)
        } else {
            for dir in PhotoStore.allDirectories { PhotoStore.removeEverywhere(dir.appendingPathComponent(file)) }
            have.remove(file)
        }
        images[file] = nil
        version += 1
    }

    // MARK: The picture

    nonisolated static let side = 240

    /// The middle square, 240 pixels, on white (Teams cuts its pictures round, and the corners would turn black).
    nonisolated static func small(_ data: Data) -> Data? {
        guard let image = thumb(data, side * 2) else { return nil }
        let s = min(image.width, image.height)
        guard s > 0, let cut = image.cropping(to: CGRect(x: (image.width - s) / 2, y: (image.height - s) / 2, width: s, height: s)), let c = canvas(min(side, s)) else { return nil }
        c.draw(cut, in: CGRect(x: 0, y: 0, width: c.width, height: c.height))
        guard let made = c.makeImage() else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, made, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    /// Teams draws a letter on one flat colour for someone with no photo. A photo is never that even.
    nonisolated static func isPhoto(_ data: Data) -> Bool {
        let n = 32
        guard let image = thumb(data, n * 4), let c = canvas(n) else { return false }
        c.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        guard let raw = c.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        var px: [(Int, Int, Int)] = []
        for y in 0..<n { for x in 0..<n where (x * 2 - n + 1) * (x * 2 - n + 1) + (y * 2 - n + 1) * (y * 2 - n + 1) < (n - 4) * (n - 4) {
            let i = y * c.bytesPerRow + x * 4
            px.append((Int(raw[i]), Int(raw[i + 1]), Int(raw[i + 2])))
        } }
        let most = px.map { a in px.filter { b in abs(a.0 - b.0) <= 8 && abs(a.1 - b.1) <= 8 && abs(a.2 - b.2) <= 8 }.count }.max() ?? 0
        return !px.isEmpty && Double(most) / Double(px.count) < 0.4
    }

    nonisolated private static func canvas(_ side: Int) -> CGContext? {
        guard let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: side, height: side))
        return c
    }

    nonisolated private static func thumb(_ data: Data, _ most: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: most] as CFDictionary)
    }
}

/// A person's photo cut round, over whatever stands there without one.
struct PhotoOver: ViewModifier {
    let name: String?
    let side: CGFloat
    @ObservedObject private var photos = PersonPhotos.shared
    func body(content: Content) -> some View {
        content.overlay { if let name, let i = photos.image(name) { i.resizable().scaledToFill().frame(width: side, height: side).clipShape(Circle()).accessibilityHidden(true) } }
    }
}
extension View { func photo(of name: String?, side: CGFloat) -> some View { modifier(PhotoOver(name: name, side: side)) } }
