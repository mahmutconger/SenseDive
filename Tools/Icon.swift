import AppKit
let dir = URL(fileURLWithPath:CommandLine.arguments[1])
for size in [16,32,128,256,512] {
    for factor in [1,2] {
        let pixels = size * factor
        let r = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let ctx = NSGraphicsContext(bitmapImageRep:r)!
        NSGraphicsContext.current = ctx
        let scale = CGFloat(pixels)/1024
        ctx.cgContext.scaleBy(x:scale,y:scale)
        let base = NSBezierPath(roundedRect:NSRect(x:64,y:64,width:896,height:896),xRadius:220,yRadius:220)
        NSGradient(starting:NSColor(srgbRed:0.07,green:0.36,blue:0.37,alpha:1),ending:NSColor(srgbRed:0.025,green:0.13,blue:0.22,alpha:1))!.draw(in:base,angle:-90)
        let cream = NSColor(srgbRed:0.64,green:1,blue:0.83,alpha:1)
        for (i,h) in [130,310,198,520,350,222,104].enumerated() {
            (i == 3 ? NSColor.white : cream).setFill()
            NSBezierPath(roundedRect:NSRect(x:181+i*99,y:512-h/2,width:68,height:h),xRadius:34,yRadius:34).fill()
        }
        NSGraphicsContext.current = nil
        let name = "icon_\(size)x\(size)" + (factor == 2 ? "@2x": "") + ".png"
        try r.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(name))
    }
}
