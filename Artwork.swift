import SwiftUI

struct FoxMark: View {
    private static let mark=NSImage(contentsOf:resources.appendingPathComponent("FoxMark.svg"))
    var body:some View {
        if let mark=Self.mark {
            Image(nsImage:mark).renderingMode(.original).resizable().scaledToFit()
                .frame(width:53,height:53).accessibilityHidden(true)
        }
    }
}

struct Portrait: View {
    let fighter:String
    let costume:Int
    private static let cache=NSCache<NSString,NSImage>()
    private var picture:NSImage? {
        let key="\(fighter)-\(costume+1)"
        if let image=Self.cache.object(forKey:key as NSString) {return image}
        guard let image=NSImage(contentsOf:resources.appendingPathComponent("Portraits/\(key).webp")) else {return nil}
        Self.cache.countLimit=8
        Self.cache.setObject(image,forKey:key as NSString)
        return image
    }
    var body:some View {
        if let picture {
            Image(nsImage:picture).resizable().scaledToFit()
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

struct RankBadge: View {
    let model:Model
    var size:CGFloat = 24
    private static let images:[String:NSImage] = {
        var result=[String:NSImage]()
        for key in Model.ranks.keys where key != "super-gm" {
            result[key]=NSImage(contentsOf:resources.appendingPathComponent("Ranks/\(key).svg"))
        }
        return result
    }()
    static func key(_ name:String) -> String? {
        if name=="super-gm" || name=="gm-v1" {return "gm"}
        return Model.ranks[name] == nil ? nil : name
    }
    var body:some View {
        if let key=Self.key(model.name), let icon=Self.images[key] {
            Image(nsImage:icon).renderingMode(.original).resizable().scaledToFit()
                .frame(width:size,height:size).accessibilityHidden(true)
        }
    }
}
