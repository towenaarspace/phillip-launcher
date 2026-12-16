import AppKit
import SwiftUI

let modelFolder = root.appendingPathComponent("Models",isDirectory:true)

struct LocalModel: Equatable, Identifiable {
    let file: URL
    let bytes: Int
    let inode: UInt64
    let modified: Date
    var id: String { file.path }
    var partial: Bool { file.pathExtension=="part" }
    var name: String { file.lastPathComponent }
    var version: String { file.deletingLastPathComponent().lastPathComponent }

    static func inspect(_ file:URL, under base:URL) -> LocalModel? {
        let folder=file.deletingLastPathComponent()
        guard folder.deletingLastPathComponent().standardizedFileURL.path==base.standardizedFileURL.path,
              folder.lastPathComponent.range(of:"^[0-9a-f]{16}$",options:.regularExpression) != nil,
              file.lastPathComponent.hasSuffix(".onnx") || file.lastPathComponent.hasSuffix(".onnx.part"),
              (try? fm.attributesOfItem(atPath:base.path)[.type] as? FileAttributeType) == .typeDirectory,
              (try? fm.attributesOfItem(atPath:folder.path)[.type] as? FileAttributeType) == .typeDirectory,
              let attr=try? fm.attributesOfItem(atPath:file.path),
              attr[.type] as? FileAttributeType == .typeRegular,
              let bytes=attr[.size] as? Int,let inode=attr[.systemFileNumber] as? UInt64,
              let modified=attr[.modificationDate] as? Date else {return nil}
        return LocalModel(file:file,bytes:bytes,inode:inode,modified:modified)
    }

    func remove(under base:URL, move:(URL)throws->Void) throws {
        guard LocalModel.inspect(file,under:base)==self else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        try move(file)
    }
}

@MainActor final class Downloads:ObservableObject {
    let base:URL
    @Published private(set) var files:[LocalModel]=[]
    @Published var pending:LocalModel?
    @Published var problem:String?
    private var watchers:[String:DispatchSourceFileSystemObject]=[:]
    private var scheduled:DispatchWorkItem?
    private var lastScanError:String?

    init(base:URL=modelFolder) {self.base=base}
    var total:Int {files.reduce(0){$0+$1.bytes}}
    private func matches(_ item:LocalModel, _ model:Model) -> Bool {
        let file=item.partial ? item.file.deletingPathExtension() : item.file
        return item.version == String(model.sha256.prefix(16)) && file.lastPathComponent == (model.url as NSString).lastPathComponent
    }
    func entry(_ model:Model)->LocalModel? { files.first{!$0.partial && matches($0,model)} }

    func watch(_ folder:URL) {
        // Leave descriptor headroom for the UI and runtime on very large caches.
        guard watchers[folder.path]==nil,watchers.count<128 else {return}
        let fd=open(folder.path,O_EVTONLY | O_NOFOLLOW)
        guard fd>=0 else {return}
        let source=DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,eventMask:[.write,.delete,.rename,.revoke],queue:.main)
        source.setCancelHandler{close(fd)}
        source.setEventHandler{[weak self] in
            guard let self else{return}
            if let source=self.watchers[folder.path],!source.data.intersection([.delete,.rename,.revoke]).isEmpty {
                self.watchers.removeValue(forKey:folder.path)?.cancel()
            }
            self.scheduled?.cancel()
            let item=DispatchWorkItem{[weak self] in self?.scan()}
            self.scheduled=item
            DispatchQueue.main.asyncAfter(deadline:.now()+0.15,execute:item)
        }
        watchers[folder.path]=source
        source.resume()
    }

    func scan() {
        do {
            try fm.createDirectory(at:base,withIntermediateDirectories:true)
            guard try fm.attributesOfItem(atPath:base.path)[.type] as? FileAttributeType == .typeDirectory else {
                throw CocoaError(.fileReadUnsupportedScheme)
            }
            watch(base)
            var paths:Set<String>=[base.path]
            var found=[LocalModel]()
            let folders=try fm.contentsOfDirectory(at:base,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
            for folder in folders {
                guard folder.lastPathComponent.range(of:"^[0-9a-f]{16}$",options:.regularExpression) != nil,
                      (try? fm.attributesOfItem(atPath:folder.path)[.type] as? FileAttributeType) == .typeDirectory else {continue}
                paths.insert(folder.path)
                watch(folder)
                let children=(try? fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)) ?? []
                found += children.compactMap{LocalModel.inspect($0,under:base)}
            }
            for key in Array(watchers.keys) where !paths.contains(key) {
                watchers.removeValue(forKey:key)?.cancel()
            }
            found.sort{$0.modified != $1.modified ? $0.modified > $1.modified : $0.id < $1.id}
            if found != files {files=found}
            lastScanError=nil
        } catch {
            if lastScanError != error.localizedDescription {problem=error.localizedDescription}
            lastScanError=error.localizedDescription
        }
    }
    func reveal(_ item:LocalModel?=nil) {
        scan()
        if let item, files.contains(item) {
            NSWorkspace.shared.activateFileViewerSelecting([item.file])
        } else if !NSWorkspace.shared.open(base) {
            problem="Unable to open the Models folder."
        }
    }
    func updates(in catalog:Catalog)->[Model] {
        var names=Set<String>()
        for item in files {
            let filename=item.partial ? item.file.deletingPathExtension() : item.file
            let info=filename.deletingLastPathComponent().appendingPathComponent("info.json")
            if let current=catalog.models.first(where:{matches(item,$0)}) {
                names.insert(current.name)
            } else if (try? fm.attributesOfItem(atPath:info.path)[.type] as? FileAttributeType) == .typeRegular,
                      field(info,"sha256").hasPrefix(item.version),
                      URL(string:field(info,"url"))?.lastPathComponent==filename.lastPathComponent {
                names.insert(field(info,"name"))
            }
        }
        return catalog.models.filter {names.contains($0.name) && !$0.characters.isEmpty && entry($0)?.bytes != $0.size}
    }

    func clear(_ snapshot:[LocalModel],move:(URL)throws->Void = {try fm.trashItem(at:$0,resultingItemURL:nil)}) {
        var skipped=0
        for item in snapshot {
            do {try item.remove(under:base,move:move)}
            catch {skipped+=1}
        }
        scan()
        if skipped>0 {problem="Skipped \(skipped) changed, missing or inaccessible file(s)."}
    }
    func trash(_ item:LocalModel) {
        defer {scan()}
        do {
            try item.remove(under:base){try fm.trashItem(at:$0,resultingItemURL:nil)}
        } catch {
            problem=LocalModel.inspect(item.file,under:base) != item ?
                "The file changed or was already removed. No other file was moved." : error.localizedDescription
        }
    }
}

struct DownloadList:View {
    @ObservedObject var store:Downloads
    @ObservedObject var engine:Engine
    private var catalog:Catalog {engine.catalog}
    private var busy:Bool {engine.busy}
    @State private var clearing=[LocalModel]()
    @State private var updating=[Model]()
    @State private var awaitingCheck=false
    @State private var feedback=""
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:14) {
                Text("Data Management").font(.title2.bold())
                Text("\(store.files.count) \(store.files.count == 1 ? "file":"files")  ·  \(megabytes(store.total))").foregroundStyle(muted)
                Spacer()
                Button {
                    store.scan()
                    feedback=""
                    awaitingCheck=true
                    engine.checkCatalog()
                } label:{Label(awaitingCheck ? "Checking…" : "Update Cache",systemImage:"arrow.clockwise")}
                    .buttonStyle(.bordered).disabled(busy || engine.checking)
                    .help("Rescan the cache and check downloaded models for updates")
                Button {
                    store.scan()
                    clearing=store.files
                } label:{Label("Clear Cache",systemImage:"trash").foregroundStyle(redInk)}
                    .buttonStyle(.bordered).disabled(busy || awaitingCheck || store.files.isEmpty)
                Button {store.reveal()} label:{Label("Open Models Folder",systemImage:"folder")}.buttonStyle(.bordered)
            }.padding(20)
            Divider()
            if store.files.isEmpty {
                VStack(spacing:12) {
                    Image(systemName:"arrow.down.circle").font(.system(size:34)).foregroundStyle(redInk)
                    Text("No downloaded models").font(.title3.bold())
                    Text("Select a model on the main screen and click Download or Play.").foregroundStyle(muted)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing:0){
                        ForEach(store.files){entry in
                            downloadRow(entry)
                            Divider()
                        }
                    }
                }
            }
            HStack {
                Image(systemName:busy ? "lock":"info.circle")
                Text(busy ? "Stop the session before changing the cache." : (feedback.isEmpty ? "Clearing the cache moves model files to Trash. You can download them again at any time." : feedback))
                Spacer()
            }.foregroundStyle(muted).padding(18).background(.black.opacity(0.18))
        }
        .onChange(of:engine.checking){_,checking in
            guard awaitingCheck && !checking else {return}
            awaitingCheck=false
            store.scan()
            if engine.checkFailed {feedback="Local files refreshed. Couldn’t check for updates online."}
            else if busy {feedback="Check again after the active session ends."}
            else {
                updating=store.updates(in:catalog)
                if updating.isEmpty {feedback="Cache refreshed. No model updates available."}
            }
        }
        .onChange(of:busy){_,_ in feedback=""}
        .alert("Clear model cache?",isPresented:Binding(get:{!clearing.isEmpty},set:{if !$0 {clearing=[]}}),presenting:clearing){snapshot in
            Button("Cancel",role:.cancel){}
            Button("Move to Trash",role:.destructive){if !busy {store.clear(snapshot)}}.disabled(busy)
        } message:{snapshot in
            Text("Move \(snapshot.count) model file(s) (\(megabytes(snapshot.reduce(0){$0+$1.bytes}))) to Trash, including partial downloads? Your settings and Slippi files will stay in place.")
        }
        .alert("Update cached models?",isPresented:Binding(get:{!updating.isEmpty},set:{if !$0 {updating=[]}}),presenting:updating){items in
            Button("Cancel",role:.cancel){}
            Button("Download"){if !busy {engine.updateCache(items)}}.disabled(busy)
        } message:{items in
            Text("Download \(items.count) updated or incomplete model(s) (\(megabytes(items.reduce(0){$0+$1.size})))? Older versions stay available until you remove them.")
        }
    }
    func downloadRow(_ entry:LocalModel)->some View {
        let model=catalog.models.first{$0.file.path==entry.id}
        let state=entry.partial ? "Partial download" : (model==nil ? "Outside current catalog" : (model?.size==entry.bytes ? "Cached":"Incomplete"))
        return HStack(spacing:16){
            if let model, RankBadge.key(model.name) != nil {
                RankBadge(model:model,size:30)
            } else {
                Image(systemName:entry.partial ? "arrow.down.circle":"cpu").font(.title2).foregroundStyle(redInk)
            }
            VStack(alignment:.leading,spacing:5){
                Text(model?.label ?? entry.name).font(.headline).lineLimit(1)
                Text("\(state)  ·  \(entry.version.prefix(8))  ·  \(entry.modified.formatted(date:.abbreviated,time:.shortened))").font(.callout).foregroundStyle(muted)
            }
            Spacer()
            Text(megabytes(entry.bytes)).monospacedDigit().frame(width:104,alignment:.trailing)
            Button {store.reveal(entry)} label:{Label("Show in Finder",systemImage:"folder")}.buttonStyle(.bordered)
            Button {store.pending=entry} label:{Label("Move to Trash",systemImage:"trash").foregroundStyle(redInk)}.buttonStyle(.bordered).disabled(busy)
        }.padding(.horizontal,20).padding(.vertical,14).help(entry.file.path)
    }
}

struct DownloadActions:ViewModifier {
    @ObservedObject var store:Downloads
    let busy:Bool
    func body(content:Content)->some View {
        content
            .onAppear {store.scan()}
            .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in store.scan()}
            .onChange(of:busy){_,_ in store.scan()}
            .task {
                // Directory events cover additions and removals. Periodic scans
                // also pick up in-place truncation or a missing event.
                while !Task.isCancelled {
                    do {try await Task.sleep(nanoseconds:15_000_000_000)} catch {return}
                    store.scan()
                }
            }
            .alert("Move model to Trash?",isPresented:Binding(get:{store.pending != nil},set:{if !$0 {store.pending=nil}}),presenting:store.pending){ item in
                Button("Cancel",role:.cancel){}
                Button("Move to Trash",role:.destructive){if !busy {store.trash(item)}}.disabled(busy)
            } message:{item in
                Text("\(item.name) (\(megabytes(item.bytes))) will move to the Trash. You can restore it in Finder or download it again by pressing Play.")
            }
            .alert("Model files",isPresented:Binding(get:{store.problem != nil},set:{if !$0 {store.problem=nil}})){
                Button("OK",role:.cancel){}
            } message:{Text(store.problem ?? "")}
    }
}
