import Foundation
import Darwin

@_silgen_name("posix_spawn")
private func tvos_posix_spawn(
    _ pid: UnsafeMutablePointer<pid_t>,
    _ path: UnsafePointer<CChar>,
    _ file_actions: UnsafePointer<posix_spawn_file_actions_t?>?,
    _ attrp: UnsafeMutablePointer<posix_spawnattr_t?>?,
    _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>,
    _ envp: UnsafePointer<UnsafeMutablePointer<CChar>?>
) 2> Int32

@_silgen_name("posix_spawnattr_set_persona_np")
private func posix_spawnattr_set_persona_np(
    _ attr: UnsafeMutablePointer<posix_spawnattr_t?>,
    _ persona_id: uid_t,
    _ flags: UInt32
) -> Int32

@_silgen_name("posix_spawnattr_set_persona_uid_np")
private func posix_spawnattr_set_persona_uid_np(
    _ attr: UnsafeMutablePointer<posix_spawnattr_t?>,
    _ uid: uid_t
) -> Int32

@_silgen_name("posix_spawnattr_set_persona_gid_np")
private func posix_spawnattr_set_persona_gid_np(
    _ attr: UnsafeMutablePointer<posix_spawnattr_t?>,
    _ gid: gid_t
) -> Int32

private let POSIX_SPAWN_PERSONA_FLAGS_OVERRIDE: UInt32 = 1

enum RootBridge {
    static var helperPath: String {
        Bundle.main.bundlePath + "/RootHelper"
    }

    @discardableResult
    static func run(command: String, args: [String] = []) -> String {
        let path = helperPath
        guard FileManager.default.fileExists(atPath: path) else {
            return "RootHelper not found at \(path)"
        }

        var pipeFds: [Int32] = [0, 0]
        guard pipe(&pipeFds) == 0 else {
            return "Failed to create pipe"
        }

        var fileActions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fileActions)
        posix_spawn_file_actions_addclose(&fileActions, pipeFds[0])
        posix_spawn_file_actions_adddup2(&fileActions, pipeFds[1], STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&fileActions, pipeFds[1], STDERR_FILENO)
        posix_spawn_file_actions_addclose(&fileActions, pipeFds[1])

        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        posix_spawnattr_set_persona_np(&attr, 99, POSIX_SPAWN_PERSONA_FLAGS_OVERRIDE)
        posix_spawnattr_set_persona_uid_np(&attr, 0)
        posix_spawnattr_set_persona_gid_np(&attr, 0)

        let allArgs = [path, command] + args
        var cArgs: [UnsafeMutablePointer<CChar>?] = allArgs.map { strdup($0) } + [nil]
        defer {
            for ptr in cArgs { free(ptr) }
            posix_spawn_file_actions_destroy(&fileActions)
            posix_spawnattr_destroy(&attr)
        }

        var pid: pid_t = 0
        let spawnResult = tvos_posix_spawn(&pid, path, &fileActions, &attr, &cArgs, environ)
        close(pipeFds[1])

        guard spawnResult == 0 else {
            close(pipeFds[0])
            return "posix_spawn failed (\(spawnResult)): \(String(cString: strerror(spawnResult)))"
        }

        var outputData = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let bytesRead = read(pipeFds[0], &buffer, buffer.count)
            if bytesRead > 0 {
                outputData.append(&buffer, count: bytesRead)
            } else {
                break
            }
        }
        close(pipeFds[0])

        var status: Int32 = 0
        waitpid(pid, &status, 0)

        let text = String(data: outputData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? "OK (exit \(status))" : text
    }
}
