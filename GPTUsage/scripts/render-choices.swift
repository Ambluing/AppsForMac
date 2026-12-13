import AppKit
import ImageIO
import UniformTypeIdentifiers

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func canvas(_ w:Int, _ h:Int) -> CGContext {
    CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:space,
              bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
}
func color(_ rgb:Int, _ a:CGFloat = 1) -> CGColor {
    CGColor(srgbRed:CGFloat(rgb >> 16)/255,green:CGFloat((rgb >> 8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:a)
}
func save(_ image:CGImage, _ name:String) {
    let url = URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent(name+".png")
    let out = CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil)!
    CGImageDestinationAddImage(out,image,nil)
    precondition(CGImageDestinationFinalize(out))
}
func render(_ pearl:Bool) -> CGImage {
    let c = canvas(2048,2048)
    c.scaleBy(x:2,y:2)
    func paint(_ path:CGPath, _ colors:[Int], _ start:CGPoint, _ end:CGPoint, _ shadow:CGColor, _ blur:CGFloat, _ dy:CGFloat) {
        c.saveGState()
        c.setShadow(offset:CGSize(width:0,height:dy*2),blur:blur*2,color:shadow)
        c.setFillColor(color(colors.last!))
        c.addPath(path)
        c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(path)
        c.clip()
        let g = CGGradient(colorsSpace:space,colors:colors.map{color($0)} as CFArray,locations:nil)!
        c.drawLinearGradient(g,start:start,end:end,options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        c.setStrokeColor(color(0xffffff,0.34))
        c.setLineWidth(5)
        c.addPath(path)
        c.strokePath()
        c.restoreGState()
    }
    let tile = CGPath(roundedRect:CGRect(x:100,y:100,width:824,height:824),cornerWidth:190,cornerHeight:190,transform:nil)
    paint(tile,pearl ? [0xffffff,0xf6f9ff,0xd2ddec] : [0x66cfff,0x3264f5,0x4933bd],
          CGPoint(x:330,y:930),CGPoint(x:680,y:92),color(0x152441,0.27),26,-14)
    if pearl {
        func capsule(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ colors:[Int]) {
            let p = CGPath(roundedRect:CGRect(x:x,y:y,width:w,height:134),cornerWidth:67,cornerHeight:67,transform:nil)
            paint(p,colors,CGPoint(x:x+24,y:y+128),CGPoint(x:x+w-32,y:y),color(0x1647a7,0.23),16,-9)
        }
        capsule(242,548,540,[0x54dafa,0x228dfa,0x3351ea])
        capsule(242,342,342,[0x328ffc,0x3942cb])
        capsule(648,342,134,[0x68ead8,0x09bbaa])
    } else {
        let q = CGMutablePath()
        q.addArc(center:CGPoint(x:500,y:526),radius:213,startAngle:-0.105,endAngle: -1.4658,clockwise:false)
        let ring = q.copy(strokingWithWidth:105,lineCap:.round,lineJoin:.round,miterLimit:1)
        paint(ring,[0xffffff,0xe0efff],CGPoint(x:400,y:742),CGPoint(x:515,y:259),color(0x122583,0.34),14,-10)
        let stroke = CGMutablePath()
        stroke.move(to:CGPoint(x:501,y:526))
        stroke.addLine(to:CGPoint(x:727,y:300))
        paint(stroke.copy(strokingWithWidth:101,lineCap:.round,lineJoin:.round,miterLimit:1),
              [0xaffff0,0x43f3d9],CGPoint(x:500,y:526),CGPoint(x:727,y:300),color(0x122583,0.34),12,-7)
    }
    return c.makeImage()!
}
let sheet = canvas(1000,528)
sheet.setFillColor(color(0xe9edf4))
sheet.fill(CGRect(x:0,y:0,width:1000,height:528))
for (i,name) in ["A-Pearl","B-Quartz"].enumerated() {
    let image = render(i == 0)
    let icon = canvas(1024,1024)
    icon.interpolationQuality = .high
    icon.draw(image,in:CGRect(x:0,y:0,width:1024,height:1024))
    save(icon.makeImage()!,name)
    sheet.interpolationQuality = .high
    sheet.draw(image,in:CGRect(x:40+i*480,y:90,width:440,height:440))
    sheet.draw(image,in:CGRect(x:220+i*480,y:10,width:80,height:80))
}
save(sheet.makeImage()!,"Preview")

