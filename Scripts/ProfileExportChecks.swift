import Foundation

@main struct ProfileExportChecks {
    @MainActor static func main() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: base) }
        let store = ProfileExport(root: base)
        let data = Data("synthetic fixture only".utf8)
        let old = base.appendingPathComponent("Skydive.conf")
        let folder = base.appendingPathComponent("Skydive-Private-Export")
        let other = base.appendingPathComponent("unrelated.conf")
        try data.write(to: other)
        func check(_ value: Bool, _ name: String) {
            precondition(value, name)
            print("PASS", name)
        }
        func absent(_ url: URL) -> Bool { !fm.fileExists(atPath:url.path) }
        func rejects(_ name: String, _ action: () throws -> Void) {
            do { try action(); fatalError(name) } catch { print("PASS", name) }
        }
        try store.sweep()
        check(absent(old) && absent(folder), "idle startup")
        try data.write(to: old)
        try store.sweep()
        check(absent(old), "legacy cleanup")
        rejects("key unavailable") { _ = try store.begin { throw ProfileExport.Failure.protection } }
        check(absent(folder), "no file on provider error")
        let lease = try store.begin { data }
        check(try Data(contentsOf:lease.url) == data, "exact bytes")
        check(try fm.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int == 0o700, "directory mode")
        check(try fm.attributesOfItem(atPath: lease.url.path)[.posixPermissions] as? Int == 0o600, "file mode")
        rejects("double export") { _ = try store.begin { fatalError() } }
        rejects("sweep during share") { try store.sweep() }
        try store.finish(lease)
        check(absent(folder), "finished share")
        for outcome in ["cancel","dismiss","activity error","view closed"] {
            let next = try store.begin { data }
            try store.finish(lease)
            check(!absent(next.url), "ignore stale callback " + outcome)
            try store.finish(next)
            try store.finish(next)
            check(absent(folder), "idempotent cleanup " + outcome)
        }
        _ = try ProfileExport(root: base).begin { data }
        try store.sweep()
        check(absent(folder), "restart after interruption")
        try fm.createSymbolicLink(at: folder, withDestinationURL: base)
        rejects("directory symlink") { _ = try store.begin { fatalError() } }
        try fm.removeItem(at:folder)
        try fm.createSymbolicLink(at:old,withDestinationURL:other)
        try store.sweep()
        check(try Data(contentsOf:other) == data,"preserve symlink target")
        let bad = try store.begin { data }
        try fm.removeItem(at:bad.url)
        try fm.createDirectory(at:bad.url, withIntermediateDirectories:false)
        rejects("cleanup failure reported") { try store.finish(bad) }
        rejects("block subsequent export") { _ = try store.begin { fatalError() } }
        try fm.removeItem(at:bad.url)
        try store.sweep()
        check(try fm.contentsOfDirectory(atPath:base.path) == ["unrelated.conf"], "retry preserves unrelated data")
    }
}
