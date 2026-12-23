import Foundation
import ImageIO
import CoreGraphics
let a = CommandLine.arguments; let cols = 2; let ims = a.dropFirst(2).map { CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(fileURLWithPath:$0) as CFURL,nil)!,0,nil)! }
let w = 960, h = 540, rows = (ims.count+cols-1)/cols; let c = CGContext(data:nil,width:w*cols,height:h*rows,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!; c.interpolationQuality = .high
for (i,m) in ims.enumerated() { c.draw(m,in:CGRect(x:(i%cols)*w,y:(rows-1-i/cols)*h,width:w,height:h)) }
let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath:a[1]) as CFURL,"public.png" as CFString,1,nil)!; CGImageDestinationAddImage(d,c.makeImage()!,nil); CGImageDestinationFinalize(d)
