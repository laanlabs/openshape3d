//
//  ProjectVersionStore.swift
//  openshape3d
//
//  Project Versions (spec §13.3): earlier states of a design, kept on the
//  device. Each design (by `Project.versionsKey`) has a folder of numbered
//  snapshots — the design as an .os3d archive without its thumbnail, the
//  thumbnail beside it, and an index — written by the editor as you work
//  (`EditorView`) and listed, restored or opened as a copy from the gallery
//  (`ProjectVersionsView`). Files rather than SwiftData rows: a snapshot is a
//  whole design, and keeping it out of the store keeps the store small and
//  its schema unchanged.
//

import Foundation

struct ProjectVersionStore {
    /// One snapshot, as the index lists it.
    struct Version: Codable, Equatable, Identifiable {
        var number: Int
        var created: Date
        /// Why it was taken when not simply as you worked:
        /// "Before restoring version 3", "Restored from version 3".
        var note: String?
        /// The name you gave it ("Before the fillets"): a named version is
        /// a milestone, never dropped to make room.
        var name: String?
        var bodies: Int
        var bytes: Int
        var id: Int { number }
    }

    /// Versions kept per design besides the named ones; the oldest go first.
    static let limit = 50
    /// While editing, at most one version per this many seconds.
    static let interval: TimeInterval = 600

    let root: URL

    static let shared = ProjectVersionStore(root: FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("ProjectVersions", isDirectory: true))

    private func folder(_ key: UUID) -> URL {
        root.appendingPathComponent(key.uuidString, isDirectory: true)
    }
    private func indexURL(_ key: UUID) -> URL { folder(key).appendingPathComponent("index.json") }
    private func archiveURL(_ key: UUID, _ number: Int) -> URL { folder(key).appendingPathComponent("\(number).os3d") }
    private func thumbnailURL(_ key: UUID, _ number: Int) -> URL { folder(key).appendingPathComponent("\(number).png") }

    /// The design's versions, newest first.
    ///
    /// An index that is missing or will not decode (damaged, or written by
    /// a later build with fields this one does not know) is not "no
    /// versions": the snapshots are still on disk. They are listed from the
    /// files themselves, so nothing is hidden and `keep` numbers the next
    /// one after them instead of overwriting number 1.
    func versions(_ key: UUID) -> [Version] {
        if let data = try? Data(contentsOf: indexURL(key)),
           let list = try? JSONDecoder().decode([Version].self, from: data) {
            return list.sorted { $0.number > $1.number }
        }
        return versionsOnDisk(key)
    }

    /// The numbered snapshots in the design's folder, newest first, described
    /// from the files alone.
    private func versionsOnDisk(_ key: UUID) -> [Version] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: folder(key), includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])
        else { return [] }
        return files.compactMap { url -> Version? in
            guard url.pathExtension == "os3d", let number = Int(url.deletingPathExtension().lastPathComponent),
                  number > 0 else { return nil }
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            let bodies = (try? Data(contentsOf: url)).flatMap(ProjectArchive.decode)?.bodies.count ?? 0
            return Version(number: number, created: values?.contentModificationDate ?? .distantPast,
                           note: nil, name: nil, bodies: bodies, bytes: values?.fileSize ?? 0)
        }.sorted { $0.number > $1.number }
    }

    /// Before the index is rewritten: if the one on disk will not decode,
    /// keep it beside the new one. It may hold names and notes a later
    /// build can still read.
    private func setAsideUnreadableIndex(_ key: UUID) {
        let url = indexURL(key)
        guard let data = try? Data(contentsOf: url),
              (try? JSONDecoder().decode([Version].self, from: data)) == nil else { return }
        let aside = folder(key).appendingPathComponent("index.unreadable.json")
        if !FileManager.default.fileExists(atPath: aside.path) {
            try? FileManager.default.copyItem(at: url, to: aside)
        }
    }

    /// The highest snapshot number in the folder, whatever the index says.
    private func highestNumberOnDisk(_ key: UUID) -> Int {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder(key).path)) ?? []
        return names.compactMap { name -> Int? in
            name.hasSuffix(".os3d") ? Int(name.dropLast(5)) : nil
        }.max() ?? 0
    }

    /// A version as an archive, its thumbnail back in place.
    func archive(_ key: UUID, number: Int) -> ProjectArchive? {
        guard let data = try? Data(contentsOf: archiveURL(key, number)),
              var archive = ProjectArchive.decode(data) else { return nil }
        archive.thumbnail = thumbnail(key, number: number)
        return archive
    }

    func thumbnail(_ key: UUID, number: Int) -> Data? {
        try? Data(contentsOf: thumbnailURL(key, number))
    }

    /// What `keep` did with a design.
    enum Kept: Equatable {
        /// Written as a new version (or, for a name alone, the latest renamed).
        case written(Version)
        /// Already the latest version, byte for byte: nothing to write.
        case unchanged
        /// Could not be written (no space, no permission, would not encode).
        case failed
    }

    /// Keep `archive` as the design's next version — unless it is the same
    /// as the latest one, byte for byte (its thumbnail aside). Returns the
    /// version written.
    @discardableResult
    func record(_ archive: ProjectArchive, key: UUID, note: String? = nil, name: String? = nil,
                now: Date = Date()) -> Version? {
        if case let .written(version) = keep(archive, key: key, note: note, name: name, now: now) {
            return version
        }
        return nil
    }

    /// `record`, telling "nothing new to keep" apart from "could not keep
    /// it" — which is what a caller about to replace the design must know.
    @discardableResult
    func keep(_ archive: ProjectArchive, key: UUID, note: String? = nil, name: String? = nil,
              now: Date = Date()) -> Kept {
        let name = Self.cleaned(name)
        var bare = archive
        let thumbnail = bare.thumbnail
        bare.thumbnail = nil
        guard let data = bare.encoded() else { return .failed }
        var list = versions(key)
        if let latest = list.first,
           (try? Data(contentsOf: archiveURL(key, latest.number))) == data {
            // A note marks a moment ("Before restoring…"), so it gets its own
            // entry even when nothing changed; without one there is nothing
            // to add. Saving a name for the design as it is names the latest.
            if note == nil {
                guard let name else { return .unchanged }
                return rename(key, number: latest.number, to: name).map(Kept.written) ?? .failed
            }
        }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: folder(key), withIntermediateDirectories: true)
            // Number after every snapshot on disk, listed or not: a file the
            // index lost track of must not be overwritten.
            let next = max(list.first?.number ?? 0, highestNumberOnDisk(key)) + 1
            let version = Version(number: next, created: now, note: note, name: name,
                                  bodies: archive.bodies.count, bytes: data.count)
            try data.write(to: archiveURL(key, version.number), options: .atomic)
            if let thumbnail { try? thumbnail.write(to: thumbnailURL(key, version.number), options: .atomic) }
            list.insert(version, at: 0)
            let dropped = Self.overLimit(list)
            for old in dropped {
                try? fm.removeItem(at: archiveURL(key, old.number))
                try? fm.removeItem(at: thumbnailURL(key, old.number))
            }
            list.removeAll { dropped.contains($0) }
            setAsideUnreadableIndex(key)
            try JSONEncoder().encode(list).write(to: indexURL(key), options: .atomic)
            return .written(version)
        } catch {
            return .failed
        }
    }

    /// The unnamed versions past the newest `limit` of them (newest-first list).
    static func overLimit(_ list: [Version]) -> [Version] {
        Array(list.filter { $0.name == nil }.dropFirst(limit))
    }

    /// Name a version, or (nil / blank) take its name off. Returns it renamed.
    @discardableResult
    func rename(_ key: UUID, number: Int, to name: String?) -> Version? {
        var list = versions(key)
        guard let i = list.firstIndex(where: { $0.number == number }) else { return nil }
        list[i].name = Self.cleaned(name)
        setAsideUnreadableIndex(key)
        guard (try? JSONEncoder().encode(list).write(to: indexURL(key), options: .atomic)) != nil else { return nil }
        return list[i]
    }

    /// A name trimmed, at most 80 characters; nil when nothing is left.
    static func cleaned(_ name: String?) -> String? {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        return String(name.prefix(80))
    }

    /// Forget every version of a deleted design.
    func removeAll(_ key: UUID?) {
        guard let key else { return }
        try? FileManager.default.removeItem(at: folder(key))
    }
}
