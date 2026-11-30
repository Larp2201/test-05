import Foundation
import Vision
import CoreImage

enum BackgroundError: LocalizedError {
    case unreadable, noSubject

    var errorDescription: String? {
        switch self {
        case .unreadable: return "The image couldn't be read."
        case .noSubject: return "Couldn't find a person or object to keep."
        }
    }
}

/// Cuts the main subject out of a photo and saves it as a PNG with a see-through background.
enum BackgroundRemover {
    static func removeBackground(from url: URL) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            guard let input = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else {
                throw BackgroundError.unreadable
            }
            let image = input.transformed(by: CGAffineTransform(translationX: -input.extent.minX, y: -input.extent.minY))
            let mask = try makeMask(for: image)
            let cutout = image.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: image.extent),
                kCIInputMaskImageKey: mask
            ]).cropped(to: image.extent)

            let context = CIContext()
            let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            guard let png = context.pngRepresentation(of: cutout, format: .RGBA8, colorSpace: space) else {
                throw BackgroundError.unreadable
            }
            let name = UUID().uuidString + ".png"
            try png.write(to: Store.media(name), options: .atomic)
            return name
        }.value
    }

    private static func makeMask(for image: CIImage) throws -> CIImage {
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        if #available(iOS 17.0, *) {
            // Finds any main subject: people, animals, objects.
            let request = VNGenerateForegroundInstanceMaskRequest()
            try handler.perform([request])
            guard let result = request.results?.first, !result.allInstances.isEmpty else {
                throw BackgroundError.noSubject
            }
            let buffer = try result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler)
            return fit(CIImage(cvPixelBuffer: buffer), to: image.extent)
        } else {
            // iOS 16: people only.
            let request = VNGeneratePersonSegmentationRequest()
            request.qualityLevel = .accurate
            request.outputPixelFormat = kCVPixelFormatType_OneComponent8
            try handler.perform([request])
            guard let buffer = request.results?.first?.pixelBuffer else { throw BackgroundError.noSubject }
            return fit(CIImage(cvPixelBuffer: buffer), to: image.extent)
        }
    }

    private static func fit(_ mask: CIImage, to extent: CGRect) -> CIImage {
        let sx = extent.width / max(mask.extent.width, 1)
        let sy = extent.height / max(mask.extent.height, 1)
        return mask
            .transformed(by: CGAffineTransform(translationX: -mask.extent.minX, y: -mask.extent.minY))
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
    }
}
