import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Meeting photos, scaled to at most 1568 pixels (what Claude reads at full detail) and compressed. From 0.4 they
/// stayed on the device that took them (Application Support/Photos); from 0.9.2 they're kept in
/// an Attachments folder beside the meetings, so with sync on they reach the user's other devices through their own
/// private iCloud. Older photos are moved there when first read.
enum PhotoStore {
    static let maxPixels = 1568

    /// The Attachments folder beside the meetings, set by MeetingStore (nil before it's set: the old place). Read from
    /// background work too, so it sits behind a lock (data review 0.9.2 #7).
    static var attachments: URL? {
        get { lock.lock(); defer { lock.unlock() }; return _attachments }
        set { lock.lock(); _attachments = newValue; lock.unlock() }
    }
    /// The iCloud Attachments folder, once CloudSync knows the container: a delete for good removes the copy there
    /// too, even while this device is using its own folder (data review 0.9.2 #3).
    static var cloudAttachments: URL? {
        get { lock.lock(); defer { lock.unlock() }; return _cloud }
        set { lock.lock(); _cloud = newValue; lock.unlock() }
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var _attachments: URL?
    nonisolated(unsafe) private static var _cloud: URL?

    static var legacyDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Photos", isDirectory: true)
    }

    /// The device's own Attachments folder (beside its own meetings, used with sync off).
    static var localAttachments: URL {
        MeetingStore.defaultDirectory().appendingPathComponent("Attachments", isDirectory: true)
    }

    static var directory: URL {
        let dir = attachments ?? legacyDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Every folder a copy of an attachment can be in.
    static var allDirectories: [URL] {
        var out: [URL] = []
        for d in [attachments, localAttachments, cloudAttachments].compactMap({ $0 })
        where !out.contains(where: { $0.standardizedFileURL == d.standardizedFileURL }) { out.append(d) }
        return out
    }

    static func url(_ id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).jpg") }

    /// Scales and saves an image (any format ImageIO reads). Returns false when the data isn't an image. With a
    /// meeting, a small note beside it says which meeting it belongs to (so a device can tidy up after an older
    /// version deleted the meeting).
    @discardableResult
    static func save(_ data: Data, id: UUID, meetingID: UUID? = nil) -> Bool {
        guard let jpeg = scaledJPEG(data) else { return false }
        guard (try? jpeg.write(to: url(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { return false }
        if let meetingID { AttachmentMeta(meeting: meetingID, name: nil, kind: "photo", ext: "jpg", addedAt: Date()).write(id: id) }
        return true
    }

    static func jpeg(_ id: UUID) -> Data? {
        if let d = try? Data(contentsOf: url(id)) { return d }
        // Still in iCloud: ask for it (it shows once downloaded).
        try? FileManager.default.startDownloadingUbiquitousItem(at: url(id))
        // Taken before 0.9.2: move it beside the meetings. The old copy goes only once the new one is written.
        let old = legacyDirectory.appendingPathComponent("\(id.uuidString).jpg")
        guard attachments != nil, let d = try? Data(contentsOf: old) else { return nil }
        if (try? d.write(to: url(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil {
            try? FileManager.default.removeItem(at: old)
        }
        return d
    }

    /// Moves every photo still in the old place beside the meetings, in the background (data review 0.9.2 #8):
    /// a photo nobody opens would otherwise stay on this device only. Write first, then remove; nothing is lost.
    nonisolated static func moveLegacy(_ ids: [UUID], to dir: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: legacyDirectory.path) else { return }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        for id in ids {
            let old = legacyDirectory.appendingPathComponent("\(id.uuidString).jpg")
            let new = dir.appendingPathComponent("\(id.uuidString).jpg")
            guard fm.fileExists(atPath: old.path) else { continue }
            if fm.fileExists(atPath: new.path) || fm.fileExists(atPath: dir.appendingPathComponent(".\(id.uuidString).jpg.icloud").path) {
                try? fm.removeItem(at: old)   // already there
            } else if let d = try? Data(contentsOf: old),
                      (try? d.write(to: new, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil {
                try? fm.removeItem(at: old)
            }
        }
    }

    /// Gone from every folder it can be in (this one, the device's own, iCloud, the old Photos folder), so a later
    /// folder switch can't copy it back (data review 0.9.2 #3).
    static func delete(_ id: UUID) {
        for d in allDirectories { removeEverywhere(d.appendingPathComponent("\(id.uuidString).jpg")) }
        try? FileManager.default.removeItem(at: legacyDirectory.appendingPathComponent("\(id.uuidString).jpg"))
        AttachmentMeta.remove(id: id)
    }

    /// Removes a file, or its iCloud placeholder, through the file coordinator so iCloud deletes it everywhere.
    static func removeEverywhere(_ url: URL) {
        let fm = FileManager.default
        let placeholder = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
        guard fm.fileExists(atPath: url.path) || fm.fileExists(atPath: placeholder.path) else { return }
        var error: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &error) { u in
            if (try? fm.removeItem(at: u)) == nil { try? fm.removeItem(at: placeholder) }
        }
    }

    static func scaledJPEG(_ data: Data, maxPixels: Int = maxPixels) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixels,
              ] as CFDictionary)
        else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}

/// PDFs and text files added during a meeting (0.9.2), in the same Attachments folder as the photos. Up to 32 MB
/// (what Claude reads as a document).
enum FileStore {
    static let maxBytes = 32 * 1024 * 1024

    static func url(_ id: UUID, ext: String) -> URL { PhotoStore.directory.appendingPathComponent("\(id.uuidString).\(ext)") }

    /// A copy under the file's own name, for sharing (the kept file is named by its id).
    static func namedCopy(_ id: UUID, ext: String, name: String) -> URL? {
        let src = url(id, ext: ext)
        guard FileManager.default.fileExists(atPath: src.path) else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
        let clean = name.replacingOccurrences(of: "/", with: "-")
        let dst = dir.appendingPathComponent(clean.hasSuffix(".\(ext)") ? clean : clean + ".\(ext)")
        if !FileManager.default.fileExists(atPath: dst.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            guard (try? FileManager.default.copyItem(at: src, to: dst)) != nil else { return src }
        }
        return dst
    }

    /// Keeps a file beside the meetings, with a note saying which meeting and what it is (so a device can put it
    /// back if an older version dropped it from the meeting, data review 0.9.2 #1).
    @discardableResult
    static func save(_ data: Data, file: MeetingFile, meetingID: UUID? = nil) -> Bool {
        guard !data.isEmpty, data.count <= maxBytes else { return false }
        guard (try? data.write(to: url(file.id, ext: file.ext), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { return false }
        if let meetingID {
            AttachmentMeta(meeting: meetingID, name: file.name, kind: file.kind.rawValue, ext: file.ext, addedAt: file.addedAt).write(id: file.id)
        }
        return true
    }

    static func data(_ id: UUID, ext: String) -> Data? {
        if let d = try? Data(contentsOf: url(id, ext: ext)) { return d }
        try? FileManager.default.startDownloadingUbiquitousItem(at: url(id, ext: ext))
        return nil
    }

    /// Gone from every folder, with its note and any shared copy (data review 0.9.2 #3, #9).
    static func delete(_ id: UUID, ext: String) {
        for d in PhotoStore.allDirectories { PhotoStore.removeEverywhere(d.appendingPathComponent("\(id.uuidString).\(ext)")) }
        AttachmentMeta.remove(id: id)
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString, isDirectory: true))
    }
}

/// The note beside each attachment: which meeting it belongs to and what it is (0.9.2). Lets a device put a file back
/// on its meeting after an older version saved the meeting without it, and tidy up after an older version deleted
/// the meeting for good.
struct AttachmentMeta: Codable, Equatable {
    var meeting: UUID
    var name: String?
    /// "photo", or a MeetingFile kind.
    var kind: String
    var ext: String
    var addedAt: Date

    static func url(id: UUID, in dir: URL = PhotoStore.directory) -> URL { dir.appendingPathComponent("\(id.uuidString).meta.json") }

    func write(id: UUID) {
        guard let d = try? MeetingStore.encoder.encode(self) else { return }
        try? d.write(to: Self.url(id: id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func remove(id: UUID) {
        for d in PhotoStore.allDirectories { PhotoStore.removeEverywhere(url(id: id, in: d)) }
    }

    /// What a folder's notes say, by attachment id. Placeholders aren't read.
    static func all(in dir: URL) -> [UUID: AttachmentMeta] {
        var out: [UUID: AttachmentMeta] = [:]
        for f in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        where f.lastPathComponent.hasSuffix(".meta.json") && !f.lastPathComponent.hasPrefix(".") {
            guard let id = UUID(uuidString: String(f.lastPathComponent.dropLast(".meta.json".count))),
                  let d = try? Data(contentsOf: f), let m = try? MeetingStore.decoder.decode(AttachmentMeta.self, from: d) else { continue }
            out[id] = m
        }
        return out
    }
}
