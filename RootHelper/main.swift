import Foundation
import Darwin

setuid(0)
setgid(0)

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: RootHelper <command> [args]\n", stderr)
    exit(1)
}

let action = args[1]

switch action {
case "delete":
    guard args.count >= 3 else { exit(1) }
    do {
        try FileManager.default.removeItem(atPath: args[2])
        print("Deleted \(args[2])")
    } catch {
        fputs("Delete failed: \(error.localizedDescription)\n", stderr)
        exit(1)
    }

case "chmod":
    guard args.count >= 4, let mode = UInt16(args[2], radix: 8) else { exit(1) }
    if chmod(args[3], mode_t(mode)) != 0 {
        perror("chmod")
        exit(1)
    }
    print("chmod \(args[2]) on \(args[3])")

case "kill":
    guard args.count >= 3, let pid = Int32(args[2]) else { exit(1) }
    let sig = args.count >= 4 ? (Int32(args[3]) ?? SIGTERM) : SIGTERM
    if kill(pid, sig) != 0 {
        perror("kill")
        exit(1)
    }
    print("Sent signal \(sig) to PID \(pid)")

case "launchctl":
    guard args.count >= 4 else { exit(1) }
    let subcmd = args[2]
    let plistPath = args[3]
    var pid: pid_t = 0
    let argv: [UnsafeMutablePointer<CChar>?] = [
        strdup("/bin/launchctl"),
        strdup(subcmd),
        strdup(plistPath),
        nil
    ]
    defer { argv.forEach { free($0) } }
    let status = posix_spawn(&pid, "/bin/launchctl", nil, nil, argv, environ)
    if status == 0 {
        var exitCode: Int32 = 0
        waitpid(pid, &exitCode, 0)
        print("launchctl \(subcmd) exited with \(exitCode)")
    } else {
        fputs("posix_spawn launchctl failed: \(status)\n", stderr)
        exit(1)
    }

default:
    fputs("Unknown command: \(action)\n", stderr)
    exit(1)
}
