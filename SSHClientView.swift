import SwiftUI
import NIOCore
import NIOPosix
import NIOSSH

struct SSHClientView: View {
    @State private var host: String = "127.0.0.1"
    @State private var port: String = "22"
    @State private var username: String = "root"
    @State private var password: String = "alpine"
    @State private var commandInput: String = "uname -a && id"
    @State private var terminalOutput: String = "Spartan SSH Ready.\nEnter host credentials and run a command.\n"
    @State private var isRunning: Bool = false
    
    let quickCommands = [
        "id && uname -a",
        "launchctl list",
        "ps aux",
        "ls -la /var/mobile",
        "uicache -a",
        "killall PineBoard"
    ]
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                HStack(spacing: 14) {
                    TextField("Host / IP", text: $host)
                        .frame(maxWidth: 320)
                    TextField("Port", text: $port)
                        .frame(maxWidth: 130)
                    TextField("User", text: $username)
                        .frame(maxWidth: 220)
                    SecureField("Password", text: $password)
                        .frame(maxWidth: 260)
                }
                .padding(.horizontal, 40)
                
                HStack(spacing: 14) {
                    TextField("Command to execute...", text: $commandInput)
                    
                    Button {
                        executeSSHCommand(commandInput)
                    } label: {
                        Label(isRunning ? "Running..." : "Run", systemImage: "play.fill")
                    }
                    .disabled(isRunning || commandInput.isEmpty)
                    
                    Button("Clear") {
                        terminalOutput = ""
                    }
                }
                .padding(.horizontal, 40)
                
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(quickCommands, id: \.self) { cmd in
                            Button(cmd) {
                                commandInput = cmd
                                executeSSHCommand(cmd)
                            }
                            .font(.system(.caption, design: .monospaced))
                        }
                    }
                    .padding(.horizontal, 40)
                }
                
                ScrollView {
                    Text(terminalOutput)
                        .font(.system(.callout, design: .monospaced))
                        .foregroundColor(.green)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                }
                .background(Color.black.opacity(0.75))
                .cornerRadius(12)
                .padding(.horizontal, 40)
            }
            .navigationTitle("SSH Client & Remote Shell")
        }
    }
    
    private func executeSSHCommand(_ cmd: String) {
        guard let portNum = Int(port) else {
            terminalOutput += "\n[Error] Invalid port number.\n"
            return
        }
        
        isRunning = true
        let targetHost = host
        let targetUser = username
        let targetPass = password
        terminalOutput += "\n$ ssh \(targetUser)@\(targetHost) '\(cmd)'\n"
        
        Task.detached {
            let output = await SSHRunner.run(
                host: targetHost,
                port: portNum,
                username: targetUser,
                password: targetPass,
                command: cmd
            )
            await MainActor.run {
                terminalOutput += output + "\n"
                isRunning = false
            }
        }
    }
}

enum SSHRunner {
    static func run(host: String, port: Int, username: String, password: String, command: String) async -> String {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        defer { try? group.syncShutdownGracefully() }
        
        let collector = OutputCollector()
        
        let bootstrap = ClientBootstrap(group: group)
            .channelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    let sshHandler = NIOSSHHandler(
                        role: .client(
                            .init(
                                userAuthDelegate: PasswordAuthDelegate(username: username, password: password),
                                serverAuthDelegate: AcceptAllHostKeysDelegate()
                            )
                        ),
                        allocator: channel.allocator,
                        inboundChildChannelInitializer: nil
                    )
                    try channel.pipeline.syncOperations.addHandler(sshHandler)
                }
            }
            .channelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .connectTimeout(.seconds(10))
        
        do {
            let channel = try await bootstrap.connect(host: host, port: port).get()
            let sshHandler = try await channel.pipeline.handler(type: NIOSSHHandler.self).get()
            
            let childPromise = channel.eventLoop.makePromise(of: Channel.self)
            sshHandler.createChannel(childPromise) { childChannel, channelType in
                guard channelType == .session else {
                    return channel.eventLoop.makeFailedFuture(SSHClientError.invalidChannelType)
                }
                return childChannel.pipeline.addHandler(ExecCommandHandler(command: command, collector: collector))
            }
            
            let childChannel = try await childPromise.futureResult.get()
            try await childChannel.closeFuture.get()
            try await channel.close()
            
            let result = await collector.getOutput()
            return result.isEmpty ? "[Command completed with no output]" : result
        } catch {
            return "[SSH Error] \(error.localizedDescription)"
        }
    }
}

enum SSHClientError: Error {
    case invalidChannelType
}

actor OutputCollector {
    private var buffer = ""
    func append(_ str: String) { buffer += str }
    func getOutput() -> String { buffer }
}

final class PasswordAuthDelegate: NIOSSHClientUserAuthenticationDelegate {
    private let username: String
    private let password: String
    private var attempted = false
    
    init(username: String, password: String) {
        self.username = username
        self.password = password
    }
    
    func nextAuthenticationType(
        availableMethods: NIOSSHAvailableUserAuthenticationMethods,
        nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
    ) {
        if !attempted && availableMethods.contains(.password) {
            attempted = true
            nextChallengePromise.succeed(
                NIOSSHUserAuthenticationOffer(
                    username: username,
                    serviceName: "",
                    offer: .password(.init(password: password))
                )
            )
        } else {
            nextChallengePromise.succeed(nil)
        }
    }
}

final class AcceptAllHostKeysDelegate: NIOSSHClientServerAuthenticationDelegate {
    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        validationCompletePromise.succeed(())
    }
}

final class ExecCommandHandler: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData
    typealias OutboundOut = SSHChannelData
    
    private let command: String
    private let collector: OutputCollector
    
    init(command: String, collector: OutputCollector) {
        self.command = command
        self.collector = collector
    }
    
    func channelActive(context: ChannelHandlerContext) {
        let execRequest = SSHChannelRequestEvent.ExecRequest(command: command, wantReply: true)
        context.triggerUserOutboundEvent(execRequest, promise: nil)
    }
    
    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let channelData = unwrapInboundIn(data)
        guard case .byteBuffer(var bytes) = channelData.data,
              let str = bytes.readString(length: bytes.readableBytes) else {
            return
        }
        Task { await collector.append(str) }
    }
}
