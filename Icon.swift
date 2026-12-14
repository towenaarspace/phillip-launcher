import AppKit
let artwork = NSImage(contentsOfFile: "Phillip.png")!
let dir=URL(fileURLWithPath:".build/Phillip.iconset")
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
for n in [16,32,128,256,512] {
 for scale in 1...2 {
    let s=n*scale
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:s,pixelsHigh:s,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)
    let ctx=NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x:CGFloat(s)/100,y:CGFloat(s)/100)
    let box=NSBezierPath(roundedRect:NSRect(x:5,y:5,width:90,height:90),xRadius:21,yRadius:21)
    box.addClip()
    NSColor.black.setFill()
    box.fill()
    NSGraphicsContext.current!.imageInterpolation = .high
    artwork.draw(in: NSRect(x: 8, y: 8, width: 84, height: 84))
    NSGraphicsContext.restoreGraphicsState()
    let filename="icon_\(n)x\(n)"+(scale==2 ? "@2x":"")+".png"
    try bitmap.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(filename))
 }
}
func block(_ key:String,_ data:Data)->Data {
    var count=UInt32(data.count+8).bigEndian
    return Data(key.utf8)+Data(bytes:&count,count:4)+data
}
var data=Data()
for (key,file) in zip(["icp4","ic11","icp5","ic12","ic07","ic13","ic08","ic14","ic09","ic10"],["16x16","16x16@2x","32x32","32x32@2x","128x128","128x128@2x","256x256","256x256@2x","512x512","512x512@2x"]){
    data += block(key,try Data(contentsOf:dir.appendingPathComponent("icon_"+file+".png")))
}
try block("icns",data).write(to:URL(fileURLWithPath:"Phillip.icns"))
