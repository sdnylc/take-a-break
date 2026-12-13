import AppKit
let dir = URL(fileURLWithPath:CommandLine.arguments[1])
for base in [16,32,128,256,512] {
    for scale in [1,2] {
        let size = base * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let context = NSGraphicsContext(bitmapImageRep:bitmap)!
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x:CGFloat(size)/1024, y:CGFloat(size)/1024)
        func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat) -> NSBezierPath {
            NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:r,yRadius:r)
        }
        let shape = rect(96,96,832,832,196)
        let mint = NSColor(srgbRed:0.37,green:0.96,blue:0.75,alpha:1)
        let dark = NSColor(srgbRed:0.06,green:0.17,blue:0.21,alpha:1)
        let blue = NSColor(srgbRed:0.09,green:0.34,blue:0.36,alpha:1)
        NSGradient(starting:dark,ending:blue)!.draw(in:shape,angle:75)
        NSColor.white.set()
        let handle = rect(587,364,222,202,100)
        handle.lineWidth = 55
        handle.stroke()
        let cup = NSBezierPath()
        cup.move(to:.init(x:248,y:588))
        cup.line(to:.init(x:685,y:588))
        cup.line(to:.init(x:685,y:471))
        cup.curve(to:.init(x:478,y:254),controlPoint1:.init(x:685,y:337),controlPoint2:.init(x:591,y:254))
        cup.curve(to:.init(x:248,y:471),controlPoint1:.init(x:335,y:254),controlPoint2:.init(x:248,y:342))
        cup.close()
        cup.fill()
        mint.set()
        for x:CGFloat in [384,503] {rect(x,640,67,137,32).fill()}
        context.flushGraphics()
        NSGraphicsContext.current = nil
        let suffix = scale == 1 ? "" : "@2x"
        try bitmap.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent("icon_\(base)x\(base)\(suffix).png"))
    }
}
