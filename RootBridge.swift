import Foundation

enum RootBridge {
    static var helperPath: String {
        Bundle.main.bundleURL.appendingPathComponent("RootHelper").path
    }

    @discardableResult
    static func run(_ arguments: [String]) -> (status: Int32, output: String) {
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        posix_spawnattr_set_persona_np(&attr, 99, UInt32(POSIX_SPAWN_PERSONA_FLAGS_OVERRIDE))
        posix_spawnattr_set_persona_uid_np(&attr, 0)
        posix_spawnattr_set_persona_gid_np(&attr, 0)

        var fileActions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fileActions)

        var pipeFds: [Int32] = [0, 0]
        pipe(&pipeFds)
        posix_spawn_file_actions_adddup2(&fileActions, pipeFds[1], STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&fileActions, pipeFds[1], STDERR_FILENO)
        posix_spawn_file_actions_addclose(&fileActions, pipeFds[0])

        let allArgs = [helperPath] + arguments
        let cArgs: [UnsafeMutablePointer<CChar>?] = allArgs.map { strdup($0) } + [nil]
        defer {
            cArgs.forEach { free($0) }
            posix_spawnattr_destroy(&attr)
            posix_spawn_file_actions_destroy(&fileActions)
        }

        var pid: pid_t = 0
        let spawnResult = posix_spawn(&pid, helperPath, &fileActions, &attr, cArgs, environ)
        close(pipeFds[1])

        guard spawnResult == 0 else {
            close(pipeFds[0])
            return (spawnResult, "Failed to spawn RootHelper (\(spawnResult))")
        }

        let handle = FileHandle(fileDescriptor: pipeFds[0], closeOnDealloc: true)
        let data = handle.readDataToEndOfFile()
        var exitStatus: Int32 = 0
        waitpid(pid, &exitStatus, 0)

        let output = String(data: data, encoding: .utf8) ?? ""
        return (exitStatus, output)
    }
}
