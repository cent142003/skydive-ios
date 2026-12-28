#if EXTERNAL_TUNNEL
import Foundation
import Darwin

/// One process-wide lease. Never use user-supplied paths for staging or cleanup.
@MainActor
final class ProfileExport {
    static let shared = ProfileExport(root: FileManager.default.temporaryDirectory)
    struct Lease: Identifiable, Sendable {
        let id: UUID
        let url: URL
    }
    enum Failure: Error { case busy, unsafePath, cleanup, protection }
    private let root: URL
    private let fm = FileManager.default
    private var active: UUID?
    private var folder: URL { root.appendingPathComponent("Skydive-Private-Export", isDirectory: true) }
    private var file: URL { folder.appendingPathComponent("Skydive.conf") }
    init(root: URL) { self.root = root }

    private func kind(_ url: URL) throws -> FileAttributeType? {
        do {
            guard let type = try fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
            else { throw Failure.unsafePath }
            return type
        } catch CocoaError.fileReadNoSuchFile { return nil }
    }
    private func unlink(_ url: URL) throws {
        guard let type = try kind(url) else { return }
        guard type == .typeRegular || type == .typeSymbolicLink else { throw Failure.unsafePath }
        try fm.removeItem(at: url)
    }
    func sweep() throws {
        guard active == nil else { throw Failure.busy }
        // Never recursively remove an unexpected directory or traverse a link.
        if let type = try kind(folder) {
            guard type == .typeDirectory else { throw Failure.unsafePath }
            try unlink(file)
            guard try fm.contentsOfDirectory(atPath: folder.path).isEmpty else { throw Failure.unsafePath }
            guard rmdir(folder.path) == 0 else { throw Failure.cleanup }
        }
        try unlink(root.appendingPathComponent("Skydive.conf"))
    }
    func begin(_ profile: () throws -> Data) throws -> Lease {
        try sweep()
        let data = try profile()
        let lease = Lease(id: UUID(), url: file)
        active = lease.id
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: false,
                                   attributes: [.posixPermissions: 0o700])
            // Exclusive creation in a private directory. No atomic sibling with key bytes.
            try data.write(to: file, options: [.withoutOverwriting, .completeFileProtection])
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            #if os(iOS)
            guard try fm.attributesOfItem(atPath: file.path)[.protectionKey] as? FileProtectionType == .complete
            else { throw Failure.protection }
            #endif
            return lease
        } catch {
            do { try finish(lease) } catch { throw Failure.cleanup }
            throw error
        }
    }
    func finish(_ lease: Lease) throws {
        guard active == lease.id else { return }
        active = nil
        try sweep()
    }
}
#endif
