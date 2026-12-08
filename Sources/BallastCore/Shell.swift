import Foundation
import os

public struct CommandError: LocalizedError {
    public let message: String
    public var errorDescription: String? { message }
}

public enum Shell {
    /// Apps opened from Finder don't inherit the shell's PATH.
    static let searchPath: [String] = {
        let home = NSHomeDirectory()
        return ["/opt/homebrew/bin", "/usr/local/bin", "/usr/local/go/bin", home + "/.docker/bin", home + "/Library/pnpm",
                "/Applications/Docker.app/Contents/Resources/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
    }()

    public static func find(_ tool: String) -> String? {
        searchPath.map { $0 + "/" + tool }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    @discardableResult
    public static func run(_ tool: String, _ arguments: [String], timeout: TimeInterval = 30) throws -> Data {
        guard let executable = find(tool) else { throw CommandError(message: "\(tool) isn’t installed.") }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = searchPath.joined(separator: ":")
        process.environment = environment
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        process.standardInput = FileHandle.nullDevice

        // Drain stderr separately so neither pipe can fill up and stall the command.
        let errorText = OSAllocatedUnfairLock(initialState: Data())
        let group = DispatchGroup()
        try process.run()
        group.enter()
        DispatchQueue.global().async {
            let data = errors.fileHandleForReading.readDataToEndOfFile()
            errorText.withLock { $0 = data }
            group.leave()
        }
        let timedOut = OSAllocatedUnfairLock(initialState: false)
        let stop = DispatchWorkItem {
            timedOut.withLock { $0 = true }
            process.terminate()
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stop)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        stop.cancel()
        group.wait()

        if timedOut.withLock({ $0 }) { throw CommandError(message: "\(tool) took too long to respond.") }
        guard process.terminationStatus == 0 else {
            let text = String(decoding: errorText.withLock { $0 }, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw CommandError(message: text.isEmpty ? "\(tool) stopped with code \(process.terminationStatus)." : String(text.suffix(300)))
        }
        return data
    }
}
