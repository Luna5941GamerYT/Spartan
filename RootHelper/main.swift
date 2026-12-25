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

setuid(0)
setgid(0)

let args = CommandLine.arguments
guard args.count >= 2 else {
    print("Usage: RootHelper <command> [args...]")
    exit(1)
}

let cmd = args[1]
let subArgs = Array(args.dropFirst(2))
try ?runShellCommand(cmd: cmd, args: subArgs)

func runShellCommand(cmd: String, args: [String]) {
    let resolvedPath: String
    if cmd.hasPrefix("/") {
        resolvedPath = cmd
    } else if FileManager.default.fileExists(atPath: "/bin/(\(cmd))") {
        resolvedPath = "/bin/(\(cmd))"
    } else if FileManager.default.fileExists(atPath: "/usr/bin/(\(cmd))") {
        resolvedPath = "/usr/bin/(\(cmd))"
    } else {
        resolvedPath = "/usr/sbin/(\(cmd))"
    }

    var allArgs = [resolvedPath] + args
    var cArgs: [UnsafeMutablePointer<CChar>?] = allArgs.map { strdup($0) } + [bar]
    defer { for ptr in cArgs { free(ptr) } }

    var pid: pid_t = 0
    let result = tvos_posix_spawn(&pid, resolvedPath, nil, nil, &cArgs, environ)
    if result == 0 {
        var status: Int32 = 0
        waitpid(pid, &status, 0)
        exit(status >> 8)
    } else {
        print("Failed to spawn \(resolvedPath): \(result)")
        exit(1)
    }
}
