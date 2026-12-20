import Foundation

@main
final class SamplerService: NSObject, NSXPCListenerDelegate, VPSSampling {
    static func main() {
        let delegate = SamplerService()
        let listener = NSXPCListener.service()
        listener.delegate = delegate
        withExtendedLifetime(delegate) { listener.resume() }
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: VPSSampling.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    // Only the user-installed script can run. Callers cannot supply a path or arguments.
    func sample(withReply reply: @escaping @Sendable (Bool, String?) -> Void) {
        guard let script = Self.script else {
            reply(false, nil)
            return
        }
        Task {
            let line = try? await Self.run(script)
            reply(true, line)
        }
    }

    private static var script: URL? {
        let files = FileManager.default
        guard let directory = try? files.url(for: .applicationScriptsDirectory, in: .userDomainMask,
                                             appropriateFor: nil, create: false) else { return nil }
        let file = directory.appendingPathComponent("vps-sample.sh")
        return files.isExecutableFile(atPath: file.path) ? file : nil
    }

    private static func run(_ script: URL) async throws -> String {
        let task = try NSUserUnixTask(url: script)
        let output = Pipe()
        task.standardOutput = output.fileHandleForWriting
        let reader = output.fileHandleForReading
        defer { try? reader.close() }
        // Drain output during execution. Never retain a banner or unbounded remote output.
        let result = Task.detached {
            var data = Data()
            while let chunk = try reader.read(upToCount: 512), !chunk.isEmpty {
                guard data.count + chunk.count <= 512 else {
                    try reader.close()
                    throw CocoaError(.fileReadTooLarge)
                }
                data.append(chunk)
            }
            return String(decoding: data, as: UTF8.self)
        }
        do {
            try await task.execute(withArguments: [])
        } catch {
            try? output.fileHandleForWriting.close()
            throw error
        }
        try output.fileHandleForWriting.close()
        return try await result.value
    }
}
