import Foundation
import AVFoundation
import Vision
import AppKit
import CoreImage



// Remove the background of a video
final class Vision_Image_Processing {
    weak var delegate: VisionImageProcessingDelegate?
    private var metalRenderer: MetalRenderer?
   
    init() {
        self.metalRenderer = MetalRenderer()
    }
    

    
    // Main flow - runs every frame
    func processFrame(pixelBuffer: CVPixelBuffer) {
        /// Generate mask
        let mask = generateMask(from: pixelBuffer)
        /// Composite frame
        guard let outputBuffer = metalRenderer?.renderForegroundOverBlueBackground(
            foreground: pixelBuffer,
            mask: mask
        ) else { return }
        /// Send to delegate
        delegate?.didProcessFrame(outputBuffer)
    }
    
    
    
    // Mask generation
    private func generateMask(from pixelBuffer: CVPixelBuffer) -> CVPixelBuffer {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .balanced
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:])
        do {
            try handler.perform([request])
            guard let observation = request.results?.first else { return pixelBuffer }
            let maskBuffer = observation.pixelBuffer
            // Duplicate the buffer so we own it
                   if let copy = duplicatePixelBuffer(maskBuffer) {
                       return copy
                   } else {
                       return pixelBuffer
                   }
        } catch(let error){
            print("Failed to generate mask: \(error)")
            return pixelBuffer
        }
    }
    
    
    
    // Simple buffer duplication for safe use
    func duplicatePixelBuffer(_ buffer: CVPixelBuffer) -> CVPixelBuffer? {
        var copy: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            CVPixelBufferGetWidth(buffer),
            CVPixelBufferGetHeight(buffer),
            CVPixelBufferGetPixelFormatType(buffer),
            nil,
            &copy
        )
        guard status == kCVReturnSuccess, let dst = copy else { return nil }
        
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        CVPixelBufferLockBaseAddress(dst, [])
        if let srcBase = CVPixelBufferGetBaseAddress(buffer),
           let dstBase = CVPixelBufferGetBaseAddress(dst) {
            let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
            let height = CVPixelBufferGetHeight(buffer)
            memcpy(dstBase, srcBase, bytesPerRow * height)
        }
        CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
        CVPixelBufferUnlockBaseAddress(dst, [])
        
        return dst
    }
}
