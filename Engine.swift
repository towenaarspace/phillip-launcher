import SwiftUI
import AppKit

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
let account = slippi.appendingPathComponent("Slippi/user.json")
let detectedCode = field(account,"connectCode")
let player = field(account,"displayName")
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
    var cached:Bool {
        let file=root.appendingPathComponent("Models/\(sha256.prefix(16))/\((url as NSString).lastPathComponent)")
        return (try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize) == size
    }
    var label:String {
        ["gm":"Grandmaster","super-gm":"Super Grandmaster","plat":"Platinum","gm-v1":"Grandmaster v1","medium-v1":"Medium v1","SFIL":"SFIL"][name] ?? (name.contains("_") ? name : name.capitalized)
    }
}
enum SortField:String,CaseIterable {
    case model="Model", updated="Updated", size="Size", cached="Cached", delay="Delay", rating="Rating"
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
struct Catalog:Decodable {let models:[Model]}
let models = (try? JSONDecoder().decode(Catalog.self,from:Data(contentsOf:resources.appendingPathComponent("index.json"))).models) ?? []
let fighters = Set(models.flatMap{$0.characters}).sorted{title($0)<title($1)}

@MainActor final class Engine:ObservableObject {
    static let shared = Engine()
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
        guard !busy else{return}
        busy=true; failed=false; stopping=false; pending=""; offset=0; log=""
        message="Preparing Phillip…"
        Task {
            defer {
                timer?.invalidate()
                transfer=nil
                busy=false
                if stopping {message="Match stopped"; failed=false}
                stopping=false
            }
            do {
                try fm.createDirectory(at:root,withIntermediateDirectories:true)
                try Data().write(to:logFile,options:.atomic)
                timer=Timer.scheduledTimer(withTimeInterval:0.3,repeats:true){_ in Task { @MainActor in self.readLog() }}
                let runtime=root.appendingPathComponent("Runtime-4344e9d-1")
                let python=runtime.appendingPathComponent("bin/python3.12")
                if !fm.isExecutableFile(atPath:python.path){
                    message="Installing bundled engine…"
                    let staging=root.appendingPathComponent(UUID().uuidString)
                    try fm.createDirectory(at:staging,withIntermediateDirectories:true)
                    defer {try? fm.removeItem(at:staging)}
                    let rc=try await run(URL(fileURLWithPath:"/usr/bin/tar"),["-xzf",resources.appendingPathComponent("runtime.tar.gz").path,"-C",staging.path])
                    if stopping {return}
                    if rc != 0 {failed=true; message="Engine installation failed. Check Launch log."; return}
                    if fm.fileExists(atPath:runtime.path){try fm.removeItem(at:runtime)}
                    try fm.moveItem(at:staging,to:runtime)
                }
                if stopping {return}
                message="Starting engine…"
                let rc=try await run(python,["-IBu",resources.appendingPathComponent("play.py").path]+args)
                failed=rc != 0
                if !failed {message="Match ended"}
                else if !(log.split(separator:"\n").last?.hasPrefix("@@ ") ?? false){message="Engine exited (\(rc)). See Launch log."}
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
