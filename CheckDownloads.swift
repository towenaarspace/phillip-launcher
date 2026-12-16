// Build with swiftc Engine.swift Artwork.swift Downloads.swift CheckDownloads.swift -o .build/test-downloads
// The test uses a temporary cache and substitutes a move within the test directory for Trash.
import Foundation

@main struct CheckDownloads {
    @MainActor static func waitFor(_ condition:()->Bool) async throws {
        for _ in 0..<50 {
            if condition() {return}
            try await Task.sleep(nanoseconds:50_000_000)
        }
        preconditionFailure("Directory change was not detected")
    }
    @MainActor static func main() async throws {
        let fs=FileManager.default
        let temp=fs.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? fs.removeItem(at:temp)}
        let folder=temp.appendingPathComponent("Models")
        let store=Downloads(base:folder)
        store.scan()
        precondition(store.files.isEmpty && store.problem==nil)
        let hash=folder.appendingPathComponent("1234567890abcdef")
        try fs.createDirectory(at:hash,withIntermediateDirectories:true)
        let file=hash.appendingPathComponent("example.onnx")
        let info=hash.appendingPathComponent("info.json")
        let other=temp.appendingPathComponent("unrelated.onnx")
        try Data("test".utf8).write(to:file)
        try Data("{}".utf8).write(to:info)
        try Data("other".utf8).write(to:other)
        try fs.createSymbolicLink(at:hash.appendingPathComponent("link.onnx"),withDestinationURL:other)
        try fs.createSymbolicLink(at:folder.appendingPathComponent("abcdef1234567890"),withDestinationURL:temp)
        try await waitFor{store.files.count==1 && store.total==4}
        let first=store.files[0]
        let moved=temp.appendingPathComponent("moved.onnx")
        try first.remove(under:folder){try fs.moveItem(at:$0,to:moved)}
        try await waitFor{store.files.isEmpty}
        precondition(fs.fileExists(atPath:info.path) && fs.fileExists(atPath:other.path))
        try fs.moveItem(at:moved,to:file)
        try await waitFor{store.files.count==1}
        try Data("updated".utf8).write(to:file,options:.atomic)
        do {
            try first.remove(under:folder){_ in preconditionFailure("Replacement removed")}
            preconditionFailure("Replacement accepted")
        } catch {}
        try await waitFor{store.total==7}
        let part=hash.appendingPathComponent("extra.onnx.part")
        try Data("partial".utf8).write(to:part)
        try await waitFor{store.files.count==2 && store.files.contains{$0.partial}}
        try fs.moveItem(at:hash,to:temp.appendingPathComponent("outside"))
        try await waitFor{store.files.isEmpty}
        try fs.moveItem(at:temp.appendingPathComponent("outside"),to:hash)
        try await waitFor{store.files.count==2}
        try fs.removeItem(at:file)
        try await waitFor{store.files.count==1 && store.total==7}
        let model=Model(name:"example",characters:["FOX"],opponents:[],delay:1,size:4,sha256:"1234567890abcdef",url:"https://example.org/extra.onnx",ratings:nil,file_updated:nil)
        let catalog=Catalog(models:[model],checked:nil,omitted:nil)
        store.scan()
        precondition(store.updates(in:catalog).count==1)
        let old=folder.appendingPathComponent("9999999999999999")
        try fs.createDirectory(at:old,withIntermediateDirectories:true)
        let oldFile=old.appendingPathComponent("old.onnx")
        try Data("test".utf8).write(to:oldFile)
        try JSONSerialization.data(withJSONObject:["name":"example","sha256":"9999999999999999","url":"https://example.org/old.onnx"]).write(to:old.appendingPathComponent("info.json"))
        try fs.removeItem(at:part)
        store.scan()
        precondition(store.updates(in:catalog).count==1)
        try Data("test".utf8).write(to:model.file(in:folder))
        try Data("part".utf8).write(to:part)
        store.scan()
        precondition(store.updates(in:catalog).isEmpty && store.files.count==3)
        let snapshot=store.files
        try Data("changed".utf8).write(to:oldFile,options:.atomic)
        store.clear(snapshot){try fs.moveItem(at:$0,to:temp.appendingPathComponent($0.lastPathComponent))}
        precondition(store.files.count==1 && store.problem != nil)
        precondition(fs.fileExists(atPath:oldFile.path) && fs.fileExists(atPath:other.path) && fs.fileExists(atPath:info.path))
        print("Passed: cache update detection, partial downloads, bulk clearing, changed-file protection")
        print("Passed: model changes, restoration, folder changes, partial files, size totals, stale selection and symlink protection")
    }
}
