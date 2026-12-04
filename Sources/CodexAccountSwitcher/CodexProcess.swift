import Darwin
import Foundation

enum CodexProcess {
    static func environment(home: URL) -> [String: String] {
        let inherited = ProcessInfo.processInfo.environment
        var result = ["CODEX_HOME": home.path]
        for key in ["HOME", "PATH", "TMPDIR", "LANG", "LC_ALL"] { result[key] = inherited[key] }
        return result
    }

    static func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        for _ in 0..<10 {
            guard process.isRunning else { return }
            Thread.sleep(forTimeInterval: 0.02)
        }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        process.waitUntilExit()
    }
}
