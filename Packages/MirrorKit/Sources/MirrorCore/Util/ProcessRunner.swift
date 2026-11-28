import Foundation

public struct ProcessResult: Sendable {
    public let status: Int32
    public let stdout: String
    public let stderr: String
    public var ok: Bool { status == 0 }
}

public enum ProcessRunner {
    /// Runs a short-lived command and collects its output. Never blocks the caller's thread.
    public static func run(_ executable: URL,
                           _ arguments: [String],
                           environment: [String: String]? = nil,
                           timeout: TimeInterval? = 30) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<ProcessResult, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = executable
                process.arguments = arguments
                if let environment {
                    process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
                }
                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe
                process.standardInput = FileHandle.nullDevice
                do {
                    try process.run()
                } catch {
                    cont.resume(throwing: error)
                    return
                }
                if let timeout {
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                        if process.isRunning { process.terminate() }
                    }
                }
                let group = DispatchGroup()
                let box = DataBox()
                group.enter()
                DispatchQueue.global().async {
                    box.value = errPipe.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                group.wait()
                process.waitUntilExit()
                cont.resume(returning: ProcessResult(
                    status: process.terminationStatus,
                    stdout: String(decoding: outData, as: UTF8.self),
                    stderr: String(decoding: box.value, as: UTF8.self)))
            }
        }
    }
}

private final class DataBox: @unchecked Sendable {
    var value = Data()
}

/// A child process that stays alive (for example `adb shell ... app_process` running the scrcpy server).
public final class LongRunningProcess: @unchecked Sendable {
    private let process = Process()
    private let outPipe = Pipe()
    private let lock = NSLock()
    private var log = ""

    public init(executable: URL, arguments: [String]) {
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = outPipe
        process.standardError = outPipe
        process.standardInput = FileHandle.nullDevice
    }

    public func start() throws {
        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let self else { return }
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            self.lock.lock()
            self.log += String(decoding: data, as: UTF8.self)
            if self.log.count > 20_000 { self.log = String(self.log.suffix(10_000)) }
            self.lock.unlock()
        }
        try process.run()
    }

    public var isRunning: Bool { process.isRunning }

    /// Recent combined stdout/stderr, useful for error messages when the server fails to start.
    public var recentOutput: String {
        lock.lock(); defer { lock.unlock() }
        return log
    }

    public func terminate() {
        outPipe.fileHandleForReading.readabilityHandler = nil
        if process.isRunning { process.terminate() }
    }
}
