import Foundation
import Metal
import CoreImage
import CoreVideo
import CoreMedia

// MARK: The MetalRenderer is responsible for image composition using pixelbuffers
// All CoreImage/Metal work happens on a single serial queue 'renderQueue'.

enum MetalRendererError: Error {
    case failedToRender
    case failedToCreateBuffer
    case failedToCreatePool
    case invalidExtent
    case invalidMask
}


final class MetalRenderer {
    private let ciContext: CIContext
    private let device: MTLDevice

    // Init / Deinit
    init?() {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        self.device = device
        let options: [CIContextOption: Any] = [
            .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB) as Any,
            .useSoftwareRenderer: false,
            .name: "MetalRenderer-CIContext"
        ]
        self.ciContext = CIContext(mtlDevice: device, options: options)
    }

    
    // used to turn a pixelbuffer into a ciimage
    private func makeCIImage(from pb: CVPixelBuffer) -> CIImage? {
        let src = CIImage(cvPixelBuffer: pb)
        guard let cg = ciContext.createCGImage(src, from: src.extent) else { return nil }
        return CIImage(cgImage: cg)
    }
    
    
    
    // Renders a foreground over a solid blue background using a mask. Completion returns a CVPixelBuffer of the composited frame.
    func renderForegroundOverBlueBackground(
        foreground: CVPixelBuffer,
        mask: CVPixelBuffer) -> CVPixelBuffer {
            
        let buf = foreground /// fallback object just in case the rendering fails
        guard let foreground = makeCIImage(from: foreground),
            let mask = makeCIImage(from: mask) else {
            return buf
        }
        let fgExtent = foreground.extent /// fgExtent is the final size
        guard fgExtent.width.isFinite, fgExtent.height.isFinite, fgExtent.width > 0, fgExtent.height > 0 else {
            return buf
        }
        /// Background blue image cropped to foreground.
        let background = CIImage(color: CIColor(red: 0, green: 0, blue: 1)).cropped(to: fgExtent)
        /// Scale the mask to fit the background and foreground.
        guard let scaledMask = self.scaleMask(mask: mask, fgExtent: fgExtent) else {
            return buf
        }
        /// Compose the image - adding the foreground, background and the mask together
        let composited = foreground.applyingFilter(
            "CIBlendWithMask",
            parameters: [
                kCIInputBackgroundImageKey: background,
                "inputMaskImage": scaledMask
            ]
        )
                
        /// Validate composited extent & color space
        let targetRect = composited.extent.integral;
        guard targetRect.width.isFinite, targetRect.height.isFinite, targetRect.width > 0, targetRect.height > 0 else {
                return buf
            }
        
        var outBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            1280,
            720,
            kCVPixelFormatType_32BGRA,
            [
                kCVPixelBufferMetalCompatibilityKey as String: true,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:]
            ] as CFDictionary,
            &outBuffer
        )

        if status == kCVReturnSuccess, let buffer = outBuffer {
            
            guard let finalBuffer = outBuffer else {
                return buf
            }
            self.ciContext.render(composited, to: finalBuffer)
            
            return finalBuffer
        }
        return buf
    }

    
    
    
    
    // MARK: - Helpers (validation / pool management)
    
    private func makePixelBuffer(width: Int, height: Int, pixelFormat: OSType) -> CVPixelBuffer? {
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: pixelFormat,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        var pb: CVPixelBuffer?
        let st = CVPixelBufferCreate(kCFAllocatorDefault, width, height, pixelFormat, attrs as CFDictionary, &pb)
        return (st == kCVReturnSuccess) ? pb : nil
    }
    
    
    
    // Helper that sets the mask image to the size of the background and foreground 'fgExtent'.
    private func scaleMask(mask: CIImage, fgExtent: CGRect) -> CIImage? {
        let maskExtent = mask.extent
        guard maskExtent.width.isFinite, maskExtent.height.isFinite, maskExtent.width > 0, maskExtent.height > 0 else {
            return nil
        }
        let scaleX = fgExtent.width / maskExtent.width
        let scaleY = fgExtent.height / maskExtent.height
        guard scaleX.isFinite, scaleY.isFinite, scaleX > 0, scaleY > 0 else { return nil }
        return mask.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
    }
    




}
