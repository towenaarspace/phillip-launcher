import Foundation

@main struct CheckProfiles {
    static func main() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let beta = base.appendingPathComponent("netplay-beta/User/Slippi")
        let old = base.appendingPathComponent("Slippi")
        let settings = base.appendingPathComponent("Settings")
        defer { try? fm.removeItem(at:base) }
        for folder in [old,beta] {try fm.createDirectory(at:folder,withIntermediateDirectories:true)}
        func write(_ value:[String:Any],_ file:URL) throws {
            try JSONSerialization.data(withJSONObject:value).write(to:file)
        }
        try write(["uid":"1","connectCode":"ONE#1","displayName":"First"],old.appendingPathComponent("user.json"))
        try write(["uid":"2","connectCode":"TWO#2","displayName":"Second"],beta.appendingPathComponent("user.json"))
        func select(_ id:String) throws -> Profiles {
            try write(["accounts":["activeId":id],"settings":["useNetplayBeta":true]],settings)
            return Profiles.read(settings:settings,dolphin:base)
        }
        let profiles = try select("2")
        precondition(profiles.active == PlayerProfile(tag:"Second",code:"TWO#2"))
        precondition(profiles.resolve(code:" one#1 ",tag:"").tag == "First")
        precondition(profiles.resolve(code:"NEW#3",tag:"").tag.isEmpty)
        precondition(profiles.resolve(code:"NEW#3",tag:"Custom").tag == "Custom")
        precondition(profiles.resolve(code:"",tag:"Custom") == profiles.active)
        let switched = try select("1")
        precondition(switched.active.code == "ONE#1")
        let missing = try select("3")
        precondition(missing.active.code.isEmpty)
        print("Profile checks passed")
    }
}
