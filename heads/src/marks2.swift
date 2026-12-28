import Vision
import AppKit
// marks 图… ：每张图的五官点（像素，左上原点）
var out:[String:Any]=[:]
for p in CommandLine.arguments.dropFirst(){
 let im=NSImage(contentsOfFile:p)!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
 let W=im.width,H=im.height
 // 透明底先垫灰
 let c=CGContext(data:nil,width:W,height:H,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
 c.setFillColor(gray:0.9,alpha:1);c.fill(CGRect(x:0,y:0,width:W,height:H));c.draw(im,in:CGRect(x:0,y:0,width:W,height:H))
 let r=VNDetectFaceLandmarksRequest(); try! VNImageRequestHandler(cgImage:c.makeImage()!).perform([r])
 guard let f=r.results?.first,let l=f.landmarks else {continue}
 func pts(_ g:VNFaceLandmarkRegion2D?)->[[Double]]{ (g?.pointsInImage(imageSize:CGSize(width:W,height:H)) ?? []).map{[Double($0.x),Double(H)-Double($0.y)]} }
 out[p]=["w":W,"h":H,"box":[f.boundingBox.minX*Double(W),(1-f.boundingBox.maxY)*Double(H),f.boundingBox.width*Double(W),f.boundingBox.height*Double(H)],
  "le":pts(l.leftEye),"re":pts(l.rightEye),"lb":pts(l.leftEyebrow),"rb":pts(l.rightEyebrow),"nose":pts(l.nose),"lips":pts(l.outerLips),"contour":pts(l.faceContour),"inner":pts(l.innerLips),"lp":pts(l.leftPupil),"rp":pts(l.rightPupil),"crest":pts(l.noseCrest)] as [String:Any]
}
print(String(data:try! JSONSerialization.data(withJSONObject:out),encoding:.utf8)!)
