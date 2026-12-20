import Foundation

enum VPSSampler {
    // A missing installation disables monitoring. Failed samples keep it enabled for retries.
    static func sample() async -> VPSSnapshot? {
        guard let identifier = Bundle.main.bundleIdentifier else { return nil }
        let connection = NSXPCConnection(serviceName: identifier + ".sampler")
        connection.remoteObjectInterface = NSXPCInterface(with: VPSSampling.self)
        connection.resume()
        defer { connection.invalidate() }
        return await withCheckedContinuation { continuation in
            let service = connection.remoteObjectProxyWithErrorHandler { error in
                NSLog("Could not reach VPS sampler: %@", error.localizedDescription)
                continuation.resume(returning: VPSSnapshot(date: .now, line: nil))
            } as! VPSSampling
            service.sample { installed, output in
                let line = output.flatMap { VPSReading($0) == nil ? nil : $0 }
                continuation.resume(returning: installed ? VPSSnapshot(date: .now, line: line) : nil)
            }
        }
    }
}
