import SwiftUI
import Darwin

struct ProcessItem: Identifiable, Hashable {
    let id: pid_t
    let name: String
    let path: String
    let uid: uid_t
    
    var ownerLabel: String {
        switch uid {
        case 0: return "root"
        case 501: return "mobile"
        default: return "uid:\(uid)"
        }
    }
}

struct DaemonMonitorView: View {
    @State private var processes: [ProcessItem] = []
    @State private var searchText: String = ""
    @State private var onlyDaemons: Bool = true
    @State private var selectedProcess: ProcessItem?
    @State private var statusBanner: String?
    
    var filteredProcesses: [ProcessItem] {
        processes.filter { proc in
            let matchesFilter = !onlyDaemons || proc.path.contains("/libexec/") || proc.path.contains("/sbin/") || proc.path.contains("/usr/bin/") || proc.name.hasSuffix("d")
            let matchesSearch = searchText.isEmpty ||
                proc.name.localizedCaseInsensitiveContains(searchText) ||
                proc.path.localizedCaseInsensitiveContains(searchText) ||
                "\(proc.id)".contains(searchText)
            return matchesFilter && matchesSearch
        }
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                HStack(spacing: 20) {
                    TextField("Filter by daemon name, path, or PID...", text: $searchText)
                        .frame(maxWidth: 600)
                    
                    Toggle("Daemons Only", isOn: $onlyDaemons)
                        .frame(maxWidth: 280)
                    
                    Button(action: refreshProcesses) {
                        Label("Refresh (\(filteredProcesses.count))", systemImage: "arrow.clockwise")
                    }
                }
                .padding(.horizontal, 40)
                
                if let banner = statusBanner {
                    Text(banner)
                        .font(.callout)
                        .foregroundColor(.yellow)
                        .padding(.horizontal, 40)
                }
                
                List(filteredProcesses) { proc in
                    Button {
                        selectedProcess = proc
                    } label: {
                        HStack(spacing: 18) {
                            Text("\(proc.id)")
                                .font(.system(.body, design: .monospaced))
                                .foregroundColor(.cyan)
                                .frame(width: 90, alignment: .leading)
                            
                            VStack(alignment: .leading, spacing: 4) {
                                Text(proc.name)
                                    .font(.headline)
                                Text(proc.path)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            
                            Spacer()
                            
                            Text(proc.ownerLabel)
                                .font(.system(.caption, design: .monospaced))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(proc.uid == 0 ? Color.red.opacity(0.25) : Color.blue.opacity(0.25))
                                .cornerRadius(6)
                        }
                        .padding(.vertical, 6)
                    }
                }
            }
            .navigationTitle("Daemon & Process Monitor")
            .onAppear(perform: refreshProcesses)
            .sheet(item: $selectedProcess) { proc in
                ProcessActionSheet(process: proc) { message in
                    statusBanner = message
                    refreshProcesses()
                }
            }
        }
    }
    
    private func refreshProcesses() {
        var count = proc_listallpids(nil, 0)
        guard count > 0 else { return }
        
        var pids = [pid_t](repeating: 0, count: Int(count) * 2)
        count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        
        var results: [ProcessItem] = []
        let pathBufferSize = Int(MAXPATHLEN) * 4
        var pathBuffer = [CChar](repeating: 0, count: pathBufferSize)
        
        for i in 0..<Int(count) {
            let pid = pids[i]
            guard pid > 0 else { continue }
            
            var bsdInfo = proc_bsdinfo()
            let infoSize = Int32(MemoryLayout<proc_bsdinfo>.size)
            let gotInfo = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsdInfo, infoSize)
            
            let pathLen = proc_pidpath(pid, &pathBuffer, UInt32(pathBufferSize))
            let fullPath = pathLen > 0 ? String(cString: pathBuffer) : "(kernel / unknown)"
            
            let procName: String
            if !fullPath.hasPrefix("(") {
                procName = URL(fileURLWithPath: fullPath).lastPathComponent
            } else {
                procName = withUnsafePointer(to: &bsdInfo.pbi_name) {
                    $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXCOMLEN)) {
                        String(cString: $0)
                    }
                }
            }
            
            let uid = gotInfo == infoSize ? bsdInfo.pbi_uid : 0
            results.append(ProcessItem(id: pid, name: procName.isEmpty ? "PID \(pid)" : procName, path: fullPath, uid: uid))
        }
        
        processes = results.sorted { $0.name.lowercased() < $1.name.lowercased() }
    }
}

struct ProcessActionSheet: View {
    let process: ProcessItem
    let onActionComplete: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        VStack(spacing: 24) {
            Text(process.name)
                .font(.title2.bold())
            
            Text("PID: \(process.id)  |  Owner: \(process.ownerLabel)")
                .font(.headline)
                .foregroundColor(.secondary)
            
            Text(process.path)
                .font(.system(.callout, design: .monospaced))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            
            HStack(spacing: 24) {
                Button("Send SIGTERM (15)") {
                    let result = RootBridge.run(command: "kill", args: ["-15", "\(process.id)"])
                    onActionComplete("SIGTERM -> \(process.name) (\(process.id)): \(result)")
                    dismiss()
                }
                
                Button("Force Kill SIGKILL (9)", role: .destructive) {
                    let result = RootBridge.run(command: "kill", args: ["-9", "\(process.id)"])
                    onActionComplete("SIGKILL -> \(process.name) (\(process.id)): \(result)")
                    dismiss()
                }
                
                Button("Close", role: .cancel) {
                    dismiss()
                }
            }
        }
        .padding(40)
    }
}
