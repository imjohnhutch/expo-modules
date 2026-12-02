import CoreVideo
import UIKit

/// Utility functions for saving camera and depth buffers to disk.
struct ImageUtils {

    /// Save a camera pixel buffer as a JPEG file. Returns the file path.
    static func savePixelBufferAsJPEG(_ pixelBuffer: CVPixelBuffer, prefix: String) -> String? {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let context = CIContext()
        guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else {
            return nil
        }

        let uiImage = UIImage(cgImage: cgImage)
        guard let jpegData = uiImage.jpegData(compressionQuality: 0.85) else {
            return nil
        }

        let fileName = "\(prefix)_\(Int(Date().timeIntervalSince1970 * 1000)).jpg"
        let filePath = NSTemporaryDirectory() + fileName

        do {
            try jpegData.write(to: URL(fileURLWithPath: filePath))
            return filePath
        } catch {
            return nil
        }
    }

    /// Save a per-depth-pixel RGB color map. We sample the ARKit color image
    /// at each depth-pixel coordinate so the consumer can colour the cloud
    /// without decoding the JPEG client-side.
    /// File format: UInt32(width) + UInt32(height) + width*height*3 bytes
    /// of packed RGB (uint8 R, uint8 G, uint8 B). Width/height match the
    /// depth map's dimensions — same indexing on the TS side.
    static func saveColorMapAsData(
        _ colorBuffer: CVPixelBuffer,
        depthWidth: Int,
        depthHeight: Int,
        prefix: String
    ) -> String? {
        // ARKit's capturedImage is YCbCr 4:2:0 biplanar. Going through CIImage
        // → CGImage → RGBA bitmap context is the simplest correct path and
        // perf is fine for our ~2 Hz capture rate.
        let ciImage = CIImage(cvPixelBuffer: colorBuffer)
        let context = CIContext()
        guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else {
            return nil
        }

        let colorWidth = cgImage.width
        let colorHeight = cgImage.height
        let bytesPerPixel = 4
        let bytesPerRow = colorWidth * bytesPerPixel
        var rgbaData = Data(count: colorWidth * colorHeight * bytesPerPixel)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo: UInt32 = CGImageAlphaInfo.premultipliedLast.rawValue

        let drewOK = rgbaData.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) -> Bool in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: colorWidth,
                    height: colorHeight,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: colorWidth, height: colorHeight))
            return true
        }
        if !drewOK { return nil }

        let scaleX = Double(colorWidth) / Double(depthWidth)
        let scaleY = Double(colorHeight) / Double(depthHeight)

        var data = Data()
        var w = UInt32(depthWidth)
        var h = UInt32(depthHeight)
        data.append(Data(bytes: &w, count: MemoryLayout<UInt32>.size))
        data.append(Data(bytes: &h, count: MemoryLayout<UInt32>.size))

        var rgbBytes = [UInt8](repeating: 0, count: depthWidth * depthHeight * 3)
        rgbaData.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let src = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for v in 0..<depthHeight {
                let cv = min(colorHeight - 1, Int((Double(v) + 0.5) * scaleY))
                let rowBase = cv * bytesPerRow
                for u in 0..<depthWidth {
                    let cu = min(colorWidth - 1, Int((Double(u) + 0.5) * scaleX))
                    let srcOff = rowBase + cu * bytesPerPixel
                    let dstOff = (v * depthWidth + u) * 3
                    rgbBytes[dstOff]     = src[srcOff]      // R
                    rgbBytes[dstOff + 1] = src[srcOff + 1]  // G
                    rgbBytes[dstOff + 2] = src[srcOff + 2]  // B
                }
            }
        }
        data.append(rgbBytes, count: rgbBytes.count)

        let fileName = "\(prefix)_\(Int(Date().timeIntervalSince1970 * 1000)).color"
        let filePath = NSTemporaryDirectory() + fileName

        do {
            try data.write(to: URL(fileURLWithPath: filePath))
            return filePath
        } catch {
            return nil
        }
    }

    /// Save a Float32 depth map as raw binary data.
    /// File format: UInt32(width) + UInt32(height) + contiguous Float32 values.
    static func saveDepthMapAsData(_ depthMap: CVPixelBuffer, prefix: String) -> String? {
        CVPixelBufferLockBaseAddress(depthMap, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(depthMap, .readOnly) }

        let width = CVPixelBufferGetWidth(depthMap)
        let height = CVPixelBufferGetHeight(depthMap)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(depthMap)
        guard let baseAddress = CVPixelBufferGetBaseAddress(depthMap) else { return nil }

        var data = Data()

        var w = UInt32(width)
        var h = UInt32(height)
        data.append(Data(bytes: &w, count: MemoryLayout<UInt32>.size))
        data.append(Data(bytes: &h, count: MemoryLayout<UInt32>.size))

        for row in 0..<height {
            let rowStart = baseAddress.advanced(by: row * bytesPerRow)
            data.append(Data(bytes: rowStart, count: width * MemoryLayout<Float32>.size))
        }

        let fileName = "\(prefix)_\(Int(Date().timeIntervalSince1970 * 1000)).depth"
        let filePath = NSTemporaryDirectory() + fileName

        do {
            try data.write(to: URL(fileURLWithPath: filePath))
            return filePath
        } catch {
            return nil
        }
    }
}
