// Prints Apple Vision face boxes (top-left origin, pixels) for every .jpg under a folder.
import CoreGraphics
import Foundation
import ImageIO
import Vision

let dir = CommandLine.arguments[1]
let limit = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2]) ?? 3000 : 3000
let files = (FileManager.default.enumerator(atPath: dir)?.compactMap { $0 as? String } ?? [])
    .filter { $0.lowercased().hasSuffix(".jpg") }
    .sorted()
print("file,width,height,count,x,y,w,h,revision")
for file in files.prefix(limit) {
    let url = URL(fileURLWithPath: dir).appendingPathComponent(file)
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { continue }
    let request = VNDetectFaceRectanglesRequest()
    try? VNImageRequestHandler(cgImage: image, orientation: .up).perform([request])
    let width = Double(image.width), height = Double(image.height)
    let faces = request.results ?? []
    if let box = faces.max(by: { $0.boundingBox.width < $1.boundingBox.width })?.boundingBox {
        print("\(file),\(image.width),\(image.height),\(faces.count),\(box.minX * width),\((1 - box.maxY) * height),\(box.width * width),\(box.height * height),\(request.revision)")
    } else {
        print("\(file),\(image.width),\(image.height),0,,,,,\(request.revision)")
    }
}
