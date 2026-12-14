import AppKit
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
    NSGradient(starting:NSColor(red:0.25,green:0.02,blue:0.04,alpha:1),ending:.black)!.draw(in:box,angle:-90)
    func poly(_ pts:[(Int,Int)], _ color:NSColor){
        let p=NSBezierPath()
        for (i,v) in pts.enumerated(){let xy=NSPoint(x:v.0,y:v.1); if i==0 {p.move(to:xy)} else {p.line(to:xy)}}
        p.close();color.setFill();p.fill()
    }
    let red=NSColor(red:1,green:0.12,blue:0.23,alpha:1)
    poly([(16,21),(32,78),(75,78),(84,67),(78,45),(65,36),(43,36),(47,50),(62,50),(66,63),(44,63),(32,21)],red)
    poly([(39,21),(42,31),(63,31),(60,21)],.white)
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
