import Foundation

struct PlayerProfile: Equatable {
    var tag = ""
    var code = ""
    static func normalize(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}

struct Profiles {
    var active = PlayerProfile()
    var tags = [String:String]()

    func resolve(code: String, tag: String) -> PlayerProfile {
        let key = PlayerProfile.normalize(code)
        guard !key.isEmpty else { return active }
        let name = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        return PlayerProfile(tag: name.isEmpty ? tags[key] ?? "" : name, code: key)
    }

    static func read(settings: URL, dolphin: URL) -> Profiles {
        func json(_ file: URL) -> [String:Any] {
            guard let data = try? Data(contentsOf:file),
                  let object = try? JSONSerialization.jsonObject(with:data) as? [String:Any] else { return [:] }
            return object
        }
        let config = json(settings)
        let accounts = config["accounts"] as? [String:Any]
        let activeID = accounts?["activeId"] as? String ?? ""
        let list = accounts?["list"] as? [[String:Any]] ?? []
        let beta = (config["settings"] as? [String:Any])?["useNetplayBeta"] as? Bool == true
        let paths = beta ? ["netplay-beta/User","netplay/User",""] : ["netplay/User","","netplay-beta/User"]
        var result = Profiles()
        if !activeID.isEmpty {
            result.active.tag = list.first { $0["id"] as? String == activeID }?["displayName"] as? String ?? ""
        }
        for path in paths {
            let user = json(dolphin.appendingPathComponent(path).appendingPathComponent("Slippi/user.json"))
            guard let raw = user["connectCode"] as? String else { continue }
            let code = PlayerProfile.normalize(raw)
            guard !code.isEmpty else { continue }
            let tag = user["displayName"] as? String ?? ""
            if result.tags[code] == nil { result.tags[code] = tag }
            // Never pair the active account with another installation's saved code.
            guard result.active.code.isEmpty else { continue }
            if accounts != nil {
                guard !activeID.isEmpty, user["uid"] as? String == activeID else { continue }
            }
            result.active = PlayerProfile(tag: tag.isEmpty ? result.active.tag : tag, code: code)
        }
        return result
    }
}
