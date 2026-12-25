import SwiftUI

struct FileItem: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let url: URL
    let isDirectory: Bool
    let size: Int64
    let permissions: String
    let owner: String
}

struct FileBrowserView: View {
    @State private var currentURL: URL = URL(fileURLWithPath: "/")
    @State private var items: [FileItem] = []
    @State private var errorMessage: String?
    @State private var selectedFile: FileItem?
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                HStack(spacing: 16) {
                    Button {
                        if currentURL.path != "/" {
                            currentURL = currentURL.deletingLastPathComponent()
                            loadDirectory()
                        }
                    } label: {
                        Label("Up", systemImage: "arrow.up")
                    }
                    .disabled(currentURL.path == "/")
                    
                    Button("/") { navigate(to: "/") }
                    Button("/var") { navigate(to: "/var") }
                    Button("LaunchDaemons") { navigate(to: "/System/Library/LaunchDaemons") }
                    Button("/Library") { navigate(to: "/Library") }
                    
                    Spacer()
                    
                    Button(action: loadDirectory) {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .padding(.horizontal, 40)
                
                HStack {
                    Text(currentURL.path)
                        .font(.system(.callout, design: .monospaced))
                        .foregroundColor(.cyan)
                        .lineLimit(1)
                    Spacer()
                    Text("\(items.count) items")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 40)
                
                if let error = errorMessage {
                    Text(error)
                        .foregroundColor(.red)
                        .padding(.horizontal, 40)
                }
                
                List(items) { item in
                    Button {
                        if item.isDirectory {
                            currentURL = item.url
                            loadDirectory()
                        } else {
                            selectedFile = item
                        }
                    } label: {
                        HStack(spacing: 16) {
                            Image(systemName: item.isDirectory ? "folder.fill" : iconForFile(item.name))
                                .foregroundColor(item.isDirectory ? .blue : .orange)
                                .frame(width: 30)
                            
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.name)
                                    .font(.headline)
                                    .lineLimit(1)
                                Text("\(item.permissions)  •  \(item.owner)")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                            
                            Spacer()
                            
                            if !item.isDirectory {
                                Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("System File Browser")
            .onAppear(perform: loadDirectory)
            .sheet(item: $selectedFile) { file in
                FileInspectorSheet(file: file) {
                    loadDirectory()
                }
            }
        }
    }
    
    private func navigate(to path: String) {
        currentURL = URL(fileURLWithPath: path)
        loadDirectory()
    }
    
    private func loadDirectory() {
        errorMessage = nil
        let fm = FileManager.default
        do {
            let contents = try fm.contentsOfDirectory(
                at: currentURL,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                options: []
            )
            
            var loaded: [FileItem] = []
            for url in contents {
                let attrs = try? fm.attributesOfItem(atPath: url.path)
                let type = attrs?[.type] as? FileAttributeType
                let isDir = (type == .typeDirectory)
                let size = (attrs?[.size] as? Int64) ?? 0
                let posix = (attrs?[.posixPermissions] as? Int) ?? 0
                let owner = (attrs?[.ownerAccountName] as? String) ?? "?"
                
                loaded.append(FileItem(
                    name: url.lastPathComponent,
                    url: url,
                    isDirectory: isDir,
                    size: size,
                    permissions: formatPermissions(posix, isDir: isDir),
                    owner: owner
                ))
            }
            
            items = loaded.sorted {
                if $0.isDirectory != $1.isDirectory {
                    return $0.isDirectory && !$1.isDirectory
                }
                return $0.name.lowercased() < $1.name.lowercased()
            }
        } catch {
            errorMessage = "Cannot read \(currentURL.path): \(error.localizedDescription)"
            items = []
        }
    }
    
    private func formatPermissions(_ mode: Int, isDir: Bool) -> String {
        let chars: [(Int, Character)] = [
            (0o400, "r"), (0o200, "w"), (0o100, "x"),
            (0o040, "r"), (0o020, "w"), (0o010, "x"),
            (0o004, "r"), (0o002, "w"), (0o001, "x")
        ]
        var result = isDir ? "d" : "-"
        for (bit, char) in chars {
            result.append((mode & bit) != 0 ? char : "-")
        }
        return result
    }
    
    private func iconForFile(_ name: String) -> String {
        if name.hasSuffix(".plist") { return "list.bullet.rectangle" }
        if name.hasSuffix(".dylib") || name.hasSuffix(".framework") { return "shippingbox" }
        if name.hasSuffix(".log") || name.hasSuffix(".txt") || name.hasSuffix(".json") { return "doc.text" }
        return "doc"
    }
}

struct FileInspectorSheet: View {
    let file: FileItem
    let onDeleted: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var contentText: String = "Loading..."
    
    var body: some View {
        VStack(spacing: 20) {
            HStack {
                VStack(alignment: .leading) {
                    Text(file.name)
                        .font(.title3.bold())
                    Text("\(file.url.path)  (\(file.permissions) • \(file.owner))")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("Delete (Root)", role: .destructive) {
                    _ = RootBridge.run(command: "rm", args: ["-rf", file.url.path])
                    onDeleted()
                    dismiss()
                }
                Button("Close", role: .cancel) {
                    dismiss()
                }
            }
            
            ScrollView {
                Text(contentText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .background(Color.black.opacity(0.45))
            .cornerRadius(12)
        }
        .padding(40)
        .onAppear(perform: decodeFile)
    }
    
    private func decodeFile() {
        guard let data = try? Data(contentsOf: file.url) else {
            contentText = "Unable to read file directly. Try inspecting via Root SSH."
            return
        }
        
        if file.name.hasSuffix(".plist"),
           let plistObj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
           let xmlData = try? PropertyListSerialization.data(fromPropertyList: plistObj, format: .xml, options: 0),
           let xmlString = String(data: xmlData, encoding: .utf8) {
            contentText = xmlString
            return
        }
        
        if let text = String(data: data.prefix(65536), encoding: .utf8) {
            contentText = text
        } else {
            let hex = data.prefix(2048).map { String(format: "%02x", $0) }.joined(separator: " ")
            contentText = "[Binary File - First 2KB Hex]\n\n\(hex)"
        }
    }
}
