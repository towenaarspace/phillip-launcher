import SwiftUI
import AppKit

let redInk = Color(red:1,green:0.23,blue:0.3)
let panel = Color(white:0.105)
let muted = Color(white:0.69)
let line = Color.white.opacity(0.09)

let fm = FileManager.default
let resources = Bundle.main.resourceURL!
let support = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
let root = support.appendingPathComponent("Phillip II")
let launcher = support.appendingPathComponent("Slippi Launcher")
let slippi = support.appendingPathComponent("com.project-slippi.dolphin")
func field(_ file:URL, _ key:String) -> String {
    guard let data = try? Data(contentsOf:file),
          let object = try? JSONSerialization.jsonObject(with:data) as? [String:Any] else {return ""}
    return object[key] as? String ?? (object["settings"] as? [String:Any])?[key] as? String ?? ""
}
let detectedISO = field(launcher.appendingPathComponent("Settings"),"isoPath")
let stable = launcher.appendingPathComponent("netplay/Slippi Dolphin.app").path
let beta = launcher.appendingPathComponent("netplay-beta/Slippi_Dolphin.app").path
func automaticDolphin(_ data:Data?) -> String {
    guard let data, let json = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
          let settings = json["settings"] as? [String:Any] else {
        return fm.fileExists(atPath:stable) ? stable : beta
    }
    return (settings["useNetplayBeta"] as? Bool == true) ? beta : stable
}
var detectedApp:String {
    automaticDolphin(try? Data(contentsOf:launcher.appendingPathComponent("Settings")))
}
func dolphinProfile(_ executable:String) -> String {
    let isBeta = executable.contains("/netplay-beta/") || executable.contains("Slippi_Dolphin")
    return slippi.appendingPathComponent(isBeta ? "netplay-beta/User":"netplay/User").path
}
let names = ["CPTFALCON":"Captain Falcon","YLINK":"Young Link","DOC":"Dr. Mario","DK":"Donkey Kong","POPO":"Ice Climbers","GAMEANDWATCH":"Mr. Game & Watch"]
func title(_ key:String) -> String { names[key] ?? key.capitalized }
func megabytes(_ bytes:Int) -> String {
    String(format:"%.1f MB",Double(bytes)/1_000_000)
}
struct Transfer {
    let done:Int, total:Int
    var fraction:Double { Double(done)/Double(total) }
    var percent:Int { done*100/total }
    init?(_ line:String) {
        let parts=line.split(separator:" ")
        guard parts.count==3, parts[0]=="@@bytes", let received=Int(parts[1]),
              let size=Int(parts[2]), size>0, received>=0 else {return nil}
        done=min(received,size)
        total=size
    }
}
struct Model: Decodable {
    let name:String, characters:[String], opponents:[String], delay:Int, size:Int, sha256:String, url:String
    let ratings:[String:Int]?
    let file_updated:String?
    var updateDate:String {file_updated.map{String($0.prefix(10))} ?? "—"}
    var file:URL {file(in:modelFolder)}
    func file(in folder:URL)->URL {folder.appendingPathComponent("\(sha256.prefix(16))/\((url as NSString).lastPathComponent)")}
    var cached:Bool {LocalModel.inspect(file,under:modelFolder)?.bytes == size}
    // Match exact names so versioned predecessors and rated specialists stay hidden.
    static let tiers = ["bronze","silver","gold","plat","diamond","master","gm","super-gm"]
    static let ranks = ["bronze":"Bronze", "silver":"Silver", "gold":"Gold",
                        "plat":"Platinum", "diamond":"Diamond", "master":"Master",
                        "gm":"Grandmaster", "super-gm":"Super Grandmaster"]
    var isRanked:Bool { Self.ranks[name] != nil }
    var label:String {
        Self.ranks[name] ?? ["gm-v1":"Grandmaster v1","medium-v1":"Medium v1","SFIL":"SFIL"][name] ?? (name.contains("_") ? name : name.capitalized)
    }
}
enum SortField:String,CaseIterable {
    case rank="Rank", model="Model", updated="Updated", size="Size", cached="Cached", delay="Delay", rating="Rating"
    var descendingFirst:Bool { self == .updated || self == .rating || self == .cached }
    func order(_ items:[Model], fighter:String, descending:Bool) -> [Model] {
        let local = self == .cached ? Set(items.filter{$0.cached}.map{$0.name}) : Set<String>()
        func compare<T:Comparable>(_ lhs:T?, _ rhs:T?) -> Bool? {
            if lhs == rhs {return nil}
            guard let a=lhs else {return false}
            guard let b=rhs else {return true}
            return descending ? a>b : a<b
        }
        return items.sorted { a,b in
            let first:Bool?
            switch self {
            case .rank: first=compare(Model.tiers.firstIndex(of:a.name),Model.tiers.firstIndex(of:b.name))
            case .model: first=compare(a.label.lowercased(),b.label.lowercased())
            case .updated: first=compare(a.file_updated,b.file_updated)
            case .size: first=compare(a.size,b.size)
            case .cached: first=compare(local.contains(a.name) ? 1:0,local.contains(b.name) ? 1:0)
            case .delay: first=compare(a.delay,b.delay)
            case .rating: first=compare(a.ratings?[fighter],b.ratings?[fighter])
            }
            return first ?? (a.label.lowercased()<b.label.lowercased())
        }
    }
}
struct Catalog:Decodable {
    let models:[Model]
    let checked:Double?
    let omitted:Int?
    static let cache=root.appendingPathComponent("catalog-v1.json")
    static func read(_ file:URL)->Catalog? {
        guard let data=try? Data(contentsOf:file),
              let result=try? JSONDecoder().decode(Catalog.self,from:data),
              !result.models.isEmpty else{return nil}
        return result
    }
    static func initial()->Catalog {
        read(cache) ?? read(resources.appendingPathComponent("index.json")) ?? Catalog(models:[],checked:nil,omitted:nil)
    }
}

enum Runtime {
    static func run(_ url:URL, _ args:[String]) throws {
        let p=Process()
        p.executableURL=url
        p.arguments=args
        p.currentDirectoryURL=root
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 {throw CocoaError(.fileReadUnknown)}
    }
    static func prepare() throws -> URL {
        let folder=root.appendingPathComponent("Runtime-4344e9d-1")
        let python=folder.appendingPathComponent("bin/python3.12")
        if fm.isExecutableFile(atPath:python.path){return python}
        let staging=root.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:staging,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:staging)}
        try run(URL(fileURLWithPath:"/usr/bin/tar"),["-xzf",resources.appendingPathComponent("runtime.tar.gz").path,"-C",staging.path])
        if fm.isExecutableFile(atPath:python.path){return python}
        if fm.fileExists(atPath:folder.path){try fm.removeItem(at:folder)}
        try fm.moveItem(at:staging,to:folder)
        return python
    }
}

@MainActor final class Engine:ObservableObject {
    static let shared = Engine()
    @Published var catalog=Catalog.initial()
    @Published var checking=false
    @Published var checkFailed=false
    @Published var added=0
    private var setup:Task<URL,Error>?
    private var deferred:Catalog?
    private func python() async throws -> URL {
        if let setup {return try await setup.value}
        let task=Task.detached(priority:.userInitiated){try Runtime.prepare()}
        setup=task
        defer {setup=nil}
        return try await task.value
    }
    private func applyCatalog(_ result:Catalog) {
        let prior=Set(catalog.models.map{$0.sha256})
        added=result.models.filter{!prior.contains($0.sha256)}.count
        catalog=result
    }
    var catalogStatus:String {
        if checking {return "Checking…"}
        guard let checked=catalog.checked else {return checkFailed ? "Check failed · bundled list":"Bundled list"}
        let when=Date(timeIntervalSince1970:checked).formatted(date:.abbreviated,time:.shortened)
        let note=checkFailed ? "Check failed · last " : (added>0 ? "\(added) new · checked " : "Checked ")
        return note+when
    }
    func checkCatalog() {
        guard !checking else{return}
        checking=true
        Task {
            defer {checking=false}
            do {
                let executable=try await python()
                let updated=try await Task.detached(priority:.utility) {
                    try Runtime.run(executable,["-IB",resources.appendingPathComponent("catalog.py").path,Catalog.cache.path])
                    return Catalog.read(Catalog.cache)
                }.value
                guard let updated else {checkFailed=true;return}
                checkFailed=false
                if busy {deferred=updated} else {applyCatalog(updated)}
            } catch {checkFailed=true}
        }
    }

    @Published var transfer:Transfer?
    @Published var busy=false
    @Published var message="Ready for local play"
    @Published var log=""
    @Published var failed=false
    @Published var stopping=false
    var child:Process?
    private var timer:Timer?
    private let logFile=root.appendingPathComponent("Launch.log")
    private var pending=""
    private var offset:UInt64=0
    private func readLog(){
        guard let file = try? FileHandle(forReadingFrom:logFile) else{return}
        defer {try? file.close()}
        try? file.seek(toOffset:offset)
        let bytes=file.readDataToEndOfFile()
        offset += UInt64(bytes.count)
        let chunk=String(decoding:bytes,as:UTF8.self)
        if chunk.isEmpty {return}
        log=String((log+chunk).suffix(50000))
        pending += chunk
        while let end=pending.firstIndex(of:"\n"){
            let line=String(pending[..<end])
            pending.removeSubrange(...end)
            if !stopping {
                if let next=Transfer(line) {
                    transfer=next
                    message="Downloading model"
                } else if line.hasPrefix("@@ ") {
                    transfer=nil
                    message=String(line.dropFirst(3))
                }
            }
        }
    }
    private func run(_ executable:URL,_ args:[String]) async throws -> Int32 {
        let p=Process()
        p.executableURL=executable
        p.arguments=args
        p.currentDirectoryURL=root
        p.environment=ProcessInfo.processInfo.environment.merging(["PHILLIP_CACHE":root.appendingPathComponent("Models").path]){_,new in new}
        let file=try FileHandle(forWritingTo:logFile)
        try file.seekToEnd()
        p.standardOutput=file
        p.standardError=file
        child=p
        defer {child=nil; try? file.close(); readLog()}
        return try await withCheckedThrowingContinuation { continuation in
            p.terminationHandler={done in continuation.resume(returning:done.terminationStatus)}
            do {try p.run()} catch {continuation.resume(throwing:error)}
        }
    }
    func stop(){
        guard busy, !stopping else{return}
        transfer=nil
        stopping=true
        message="Stopping…"
        guard let p=child, p.isRunning else{return}
        kill(p.processIdentifier,SIGTERM)
        DispatchQueue.main.asyncAfter(deadline:.now()+5){
            if p.isRunning {
                let pid=p.processIdentifier
                kill(getpgid(pid)==pid ? -pid : pid,SIGKILL)
            }
        }
    }
    func start(_ args:[String]){
        runJobs([args])
    }
    func updateCache(_ models:[Model]){
        runJobs(models.compactMap { model in
            guard let fighter=model.characters.first else {return nil}
            return ["--download",model.name,fighter,model.sha256]
        })
    }
    private func runJobs(_ jobs:[[String]]){
        guard let args=jobs.first else {return}
        guard !busy else{return}
        let downloadOnly=args.first=="--download"
        busy=true; failed=false; stopping=false; pending=""; offset=0; log=""
        message="Preparing Phillip…"
        Task {
            defer {
                timer?.invalidate()
                transfer=nil
                busy=false
                if let deferred {applyCatalog(deferred);self.deferred=nil}
                if stopping {message=downloadOnly ? "Download stopped":"Match stopped"; failed=false}
                stopping=false
            }
            do {
                try fm.createDirectory(at:root,withIntermediateDirectories:true)
                try Data().write(to:logFile,options:.atomic)
                timer=Timer.scheduledTimer(withTimeInterval:0.3,repeats:true){_ in Task { @MainActor in self.readLog() }}
                message="Preparing bundled engine…"
                let python=try await self.python()
                if stopping {return}
                for (index,job) in jobs.enumerated() {
                    if stopping {return}
                    message=downloadOnly ? "Downloading "+job[1] : "Starting engine…"
                    let rc=try await run(python,["-IBu",resources.appendingPathComponent("play.py").path]+job)
                    if rc != 0 {
                        failed=true
                        if !(log.split(separator:"\n").last?.hasPrefix("@@ ") ?? false) {
                            message="Engine exited (\(rc)). See Settings → Launch log."
                        }
                        return
                    }
                    if index+1 < jobs.count {transfer=nil}
                }
                message=jobs.count>1 ? "Cache updated · \(jobs.count) models" : (downloadOnly ? "Model ready · "+args[1]:"Match ended")
            } catch {failed=true; message=error.localizedDescription; log+="\n"+message}
        }
    }
}
final class Delegate:NSObject,NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        let engine=Engine.shared
        if !engine.busy {return .terminateNow}
        engine.stop()
        Task { @MainActor in
            while engine.busy {try? await Task.sleep(nanoseconds:150_000_000)}
            sender.reply(toApplicationShouldTerminate:true)
        }
        return .terminateLater
    }
}
