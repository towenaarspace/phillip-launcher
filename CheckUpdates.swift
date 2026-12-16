import Foundation

@main struct CheckUpdates {
    static func main() async throws {
        func release(_ version:String,_ asset:String="Phillip-Launcher-macOS-arm64.zip",preview:Bool=false,draft:Bool=false) -> [String:Any] {
            ["tag_name":version,"assets":[["name":asset,"state":"uploaded"]],"prerelease":preview,"draft":draft]
        }
        let samples=[release("v0.9.0"),release("v0.10.0"),release("v1.0.0",preview:true),
                     release("v2.0.0",draft:true),release("v3.0.0","Windows.zip"),release("v4.0.0-beta")]
        let latest=try MacRelease.latest(JSONSerialization.data(withJSONObject:samples))
        precondition(latest.version=="0.10.0")
        precondition(latest.comparison(to:"0.9.0") == .orderedDescending)
        precondition(latest.comparison(to:"0.10.0") == .orderedSame)
        precondition(latest.comparison(to:"1.0.0") == .orderedAscending)
        precondition(latest.page.absoluteString.hasSuffix("/releases/tag/v0.10.0"))
        precondition((try? MacRelease.latest(Data("[]".utf8))) == nil)
        print("Release checks passed")
        if CommandLine.arguments.contains("--live") {
            let live=try await MacRelease.check()
            print(live.page)
        }
    }
}
