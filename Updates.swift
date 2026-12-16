import SwiftUI

struct MacRelease: Decodable {
    struct Asset: Decodable {
        let name:String
        let state:String
    }
    let tag_name:String
    let draft:Bool
    let prerelease:Bool
    let assets:[Asset]
    static let releases=URL(string:"https://github.com/towenaarspace/phillip-launcher/releases")!
    var page:URL {Self.releases.appendingPathComponent("tag").appendingPathComponent(tag_name)}
    var version:String {tag_name.hasPrefix("v") ? String(tag_name.dropFirst()) : tag_name}
    var compatible:Bool {
        !draft && !prerelease && version.range(of:#"^[0-9]+\.[0-9]+\.[0-9]+$"#,options:.regularExpression) != nil &&
        assets.contains { $0.state=="uploaded" && $0.name.lowercased().hasSuffix("-macos-arm64.zip") }
    }
    static func latest(_ data:Data) throws -> MacRelease {
        let list=try JSONDecoder().decode([MacRelease].self,from:data)
        guard let newest=list.filter({$0.compatible}).max(by:{
            $0.version.compare($1.version,options:.numeric) == .orderedAscending
        }) else {throw URLError(.resourceUnavailable)}
        return newest
    }
    static func check() async throws -> MacRelease {
        let endpoint=URL(string:"https://api.github.com/repos/towenaarspace/phillip-launcher/releases?per_page=100")!
        var request=URLRequest(url:endpoint,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:12)
        request.setValue("Phillip-Launcher-macOS",forHTTPHeaderField:"User-Agent")
        request.httpShouldHandleCookies=false
        let (data,response)=try await URLSession.shared.data(for:request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {throw URLError(.badServerResponse)}
        return try latest(data)
    }
    func comparison(to installed:String) -> ComparisonResult {
        version.compare(installed,options:.numeric)
    }
}

struct UpdateButton:View {
    private let installed=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "Unknown"
    @State private var showing=false
    @State private var result:MacRelease?
    @State private var failed=false
    @State private var attempt=0

    var body:some View {
        Button {
            result=nil
            failed=false
            showing=true
        } label:{FoxMark().contentShape(Rectangle())}
        .help("Check for app updates")
        .accessibilityLabel("Check for app updates")
        .popover(isPresented:$showing,arrowEdge:.bottom) {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text("Phillip Launcher").font(.headline)
                    Spacer()
                    Text("v"+installed).foregroundStyle(.secondary)
                }
                if let release=result {
                    switch release.comparison(to:installed) {
                    case .orderedDescending:
                        Text("Version "+release.version+" is available for Mac.")
                        Link("View update on GitHub",destination:release.page)
                    case .orderedSame:
                        Label("You’re up to date.",systemImage:"checkmark.circle")
                    case .orderedAscending:
                        Text("This build is newer than the latest Mac release on GitHub (v"+release.version+").")
                    }
                } else if failed {
                    Text("Couldn’t check for Mac updates. Check your connection or try again later.")
                    HStack {
                        Button("Retry"){failed=false;attempt+=1}.buttonStyle(.bordered)
                        Link("GitHub releases",destination:MacRelease.releases)
                    }
                } else {
                    HStack {ProgressView().controlSize(.small);Text("Checking GitHub for updates…")}
                }
            }.frame(width:290,alignment:.leading).padding(18)
            .task(id:attempt) {
                do {
                    let release=try await MacRelease.check()
                    if !Task.isCancelled {result=release}
                } catch {
                    if !Task.isCancelled {failed=true}
                }
            }
        }
    }
}
