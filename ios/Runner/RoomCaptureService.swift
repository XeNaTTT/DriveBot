import ARKit
import CoreVideo
import CoreImage

// Sensor-space checks run synchronously. No borrowed pointers escape the closures.
struct RoomCaptureService {
  static func swatch(_ image: CIImage, context: CIContext) -> [Int] {
    var bytes = [UInt8](repeating:0,count:8*8*4)
    let tiny = image.applyingFilter("CILanczosScaleTransform",parameters:["inputScale":1.0/32.0,"inputAspectRatio":1.0])
    bytes.withUnsafeMutableBytes { buffer in
      context.render(tiny,toBitmap:buffer.baseAddress!,rowBytes:32,bounds:CGRect(x:0,y:0,width:8,height:8),
                     format:.RGBA8,colorSpace:CGColorSpaceCreateDeviceRGB())
    }
    return stride(from:0,to:bytes.count,by:4).map { i in
      (Int(bytes[i])<<16) | (Int(bytes[i+1])<<8) | Int(bytes[i+2])
    }
  }

  private var last: (TimeInterval,simd_float4x4)?
  mutating func steady(_ frame: ARFrame) -> Bool {
    let pose = frame.camera.transform
    defer { last = (frame.timestamp,pose) }
    guard case .normal = frame.camera.trackingState, let (time,old) = last else { return false }
    let dt = Float(frame.timestamp-time)
    guard dt > 0, dt < 0.3 else { return false }
    return simd_distance(old.columns.3,pose.columns.3) < 0.7*dt &&
      simd_distance(old.columns.2,pose.columns.2) < 1.1*dt
  }

  static func usable(_ frame: ARFrame, corners: [CGPoint], expected: [Float]) -> Bool {
    let image = frame.capturedImage
    guard corners.count == 4, expected.count == 4, CVPixelBufferGetPlaneCount(image) == 2,
          CVPixelBufferLockBaseAddress(image,.readOnly) == kCVReturnSuccess else { return false }
    defer { CVPixelBufferUnlockBaseAddress(image,.readOnly) }
    guard let base = CVPixelBufferGetBaseAddressOfPlane(image,0) else { return false }
    let w = CVPixelBufferGetWidthOfPlane(image,0), h = CVPixelBufferGetHeightOfPlane(image,0)
    let row = CVPixelBufferGetBytesPerRowOfPlane(image,0)
    let bytes = base.assumingMemoryBound(to:UInt8.self)
    let depth = frame.sceneDepth?.depthMap
    let mask = frame.segmentationBuffer
    var locked = [CVPixelBuffer]()
    defer { for buffer in locked { CVPixelBufferUnlockBaseAddress(buffer,.readOnly) } }
    for buffer in [depth,mask].compactMap({ $0 }) {
      guard CVPixelBufferGetWidth(buffer)>0, CVPixelBufferGetHeight(buffer)>0,
            CVPixelBufferLockBaseAddress(buffer,.readOnly) == kCVReturnSuccess else { return false }
      locked.append(buffer)
    }
    var sharp = 0, clipped = 0, visible = 0
    for j in 0..<12 {
      for i in 0..<12 {
        let u = (CGFloat(i)+0.5)/12, v = (CGFloat(j)+0.5)/12
        let weights = [(1-u)*(1-v),u*(1-v),u*v,(1-u)*v]
        var x = CGFloat.zero, y = CGFloat.zero, inverse = Float.zero
        for n in 0..<4 {
          x += weights[n]*corners[n].x
          y += weights[n]*corners[n].y
          inverse += Float(weights[n])/expected[n]
        }
        let a = Int(x), b = h-1-Int(y)
        guard a>0, b>0, a<w-1, b<h-1 else { return false }
        let index = b*row+a
        let value = Int(bytes[index])
        if value<22 || value>232 { clipped += 1 }
        sharp += abs(4*value-Int(bytes[index-1])-Int(bytes[index+1])-Int(bytes[index-row])-Int(bytes[index+row]))
        func address(_ buffer: CVPixelBuffer, _ size: Int) -> UnsafeMutableRawPointer? {
          let offset = (b*CVPixelBufferGetHeight(buffer)/h)*CVPixelBufferGetBytesPerRow(buffer)
          return CVPixelBufferGetBaseAddress(buffer)?.advanced(by:offset+(a*CVPixelBufferGetWidth(buffer)/w)*size)
        }
        if let mask {
          guard CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent8,
                let p = address(mask,1), p.load(as:UInt8.self)<32 else { return false }
        }
        if let depth {
          guard CVPixelBufferGetPixelFormatType(depth) == kCVPixelFormatType_DepthFloat32,
                let p = address(depth,4) else { return false }
          let z = p.load(as:Float.self)
          if abs(z-1/inverse)<0.10 { visible += 1 }
        }
      }
    }
    return sharp>432 && clipped<24 && (depth == nil || visible>=120)
  }
}
