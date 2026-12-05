import AppKit
import CoreGraphics
import CoreImage
import PDFKit
import UniformTypeIdentifiers

public enum MediaMode: String, CaseIterable, Identifiable {
    case color = "Цветной"
    case grayscale = "Оттенки серого"
    case blackAndWhite = "Черно-белый / Текст"
    
    public var id: String { rawValue }
}

public struct FilterOptions: Equatable {
    public var brightness: Double = 0.0     // -0.5 ... 0.5
    public var contrast: Double = 1.0       // 0.5 ... 2.0
    public var saturation: Double = 1.0     // 0.0 ... 2.0
    public var sharpness: Double = 0.0      // 0.0 ... 2.0
    public var threshold: Double = 0.5      // 0.1 ... 0.9 for B&W
    
    public init() {}
    
    public var isDefault: Bool {
        return brightness == 0.0 && contrast == 1.0 && saturation == 1.0 && sharpness == 0.0
    }
    
    public mutating func reset() {
        brightness = 0.0
        contrast = 1.0
        saturation = 1.0
        sharpness = 0.0
        threshold = 0.5
    }
}

public class ImageProcessor {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    
    public static func process(
        image: NSImage,
        mediaMode: MediaMode,
        rotationDegrees: Int = 0,
        flipHorizontal: Bool = false,
        cropRectNormalized: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
        filters: FilterOptions = FilterOptions()
    ) -> NSImage {
        guard let tiffData = image.tiffRepresentation,
              let ciImage = CIImage(data: tiffData) else {
            return image
        }
        
        var current = ciImage
        
        // 1. Media mode & color adjustments
        switch mediaMode {
        case .color:
            if filters.brightness != 0.0 || filters.contrast != 1.0 || filters.saturation != 1.0 {
                if let filter = CIFilter(name: "CIColorControls") {
                    filter.setValue(current, forKey: kCIInputImageKey)
                    filter.setValue(filters.brightness, forKey: kCIInputBrightnessKey)
                    filter.setValue(filters.contrast, forKey: kCIInputContrastKey)
                    filter.setValue(filters.saturation, forKey: kCIInputSaturationKey)
                    if let out = filter.outputImage { current = out }
                }
            }
        case .grayscale:
            if let mono = CIFilter(name: "CIPhotoEffectMono") {
                mono.setValue(current, forKey: kCIInputImageKey)
                if let out = mono.outputImage { current = out }
            }
            if filters.brightness != 0.0 || filters.contrast != 1.0 {
                if let filter = CIFilter(name: "CIColorControls") {
                    filter.setValue(current, forKey: kCIInputImageKey)
                    filter.setValue(filters.brightness, forKey: kCIInputBrightnessKey)
                    filter.setValue(filters.contrast, forKey: kCIInputContrastKey)
                    filter.setValue(0.0, forKey: kCIInputSaturationKey)
                    if let out = filter.outputImage { current = out }
                }
            }
        case .blackAndWhite:
            // High contrast binarization
            if let mono = CIFilter(name: "CIPhotoEffectMono") {
                mono.setValue(current, forKey: kCIInputImageKey)
                if let out = mono.outputImage { current = out }
            }
            if let filter = CIFilter(name: "CIColorControls") {
                filter.setValue(current, forKey: kCIInputImageKey)
                filter.setValue(filters.brightness + (filters.threshold - 0.5) * -0.6, forKey: kCIInputBrightnessKey)
                filter.setValue(max(2.5, filters.contrast * 3.0), forKey: kCIInputContrastKey)
                filter.setValue(0.0, forKey: kCIInputSaturationKey)
                if let out = filter.outputImage { current = out }
            }
        }
        
        // 2. Sharpness
        if filters.sharpness > 0.0 {
            if let sharp = CIFilter(name: "CISharpenLuminance") {
                sharp.setValue(current, forKey: kCIInputImageKey)
                sharp.setValue(filters.sharpness * 1.5, forKey: kCIInputSharpnessKey)
                if let out = sharp.outputImage { current = out }
            }
        }
        
        // 3. Flip
        if flipHorizontal {
            let transform = CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -current.extent.width, y: 0)
            current = current.transformed(by: transform)
        }
        
        // 4. Rotation
        let normDeg = ((rotationDegrees % 360) + 360) % 360
        if normDeg == 90 {
            current = current.oriented(.right)
        } else if normDeg == 180 {
            current = current.oriented(.down)
        } else if normDeg == 270 {
            current = current.oriented(.left)
        }
        
        // 5. Crop
        let extent = current.extent
        if cropRectNormalized != CGRect(x: 0, y: 0, width: 1, height: 1) && cropRectNormalized.width > 0.05 && cropRectNormalized.height > 0.05 {
            // CIImage origin is bottom-left
            let cropPixelX = extent.origin.x + cropRectNormalized.origin.x * extent.width
            let cropPixelY = extent.origin.y + (1.0 - cropRectNormalized.origin.y - cropRectNormalized.height) * extent.height
            let cropPixelW = cropRectNormalized.width * extent.width
            let cropPixelH = cropRectNormalized.height * extent.height
            let targetRect = CGRect(x: cropPixelX, y: cropPixelY, width: cropPixelW, height: cropPixelH).intersection(extent)
            current = current.cropped(to: targetRect)
        }
        
        guard let cgImg = ciContext.createCGImage(current, from: current.extent) else {
            return image
        }
        
        return NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
    }
    
    public static func exportData(
        image: NSImage,
        format: ExportFormat,
        jpegQuality: Double = 0.9,
        dpi: Double = 300.0
    ) -> Data? {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        
        switch format {
        case .jpeg:
            let props: [NSBitmapImageRep.PropertyKey: Any] = [
                .compressionFactor: NSNumber(value: jpegQuality)
            ]
            return rep.representation(using: .jpeg, properties: props)
        case .png:
            return rep.representation(using: .png, properties: [:])
        case .tiff:
            return rep.representation(using: .tiff, properties: [:])
        case .pdf:
            return exportSinglePagePDF(image: image, dpi: dpi)
        }
    }
    
    public static func exportSinglePagePDF(image: NSImage, dpi: Double = 300.0) -> Data? {
        return PDFGenerator.createPDF(from: [image], dpi: dpi)
    }
}

public enum ExportFormat: String, CaseIterable, Identifiable {
    case pdf = "PDF (.pdf)"
    case jpeg = "JPEG (.jpg)"
    case png = "PNG (.png)"
    case tiff = "TIFF (.tiff)"
    
    public var id: String { rawValue }
    
    public var fileExtension: String {
        switch self {
        case .pdf: return "pdf"
        case .jpeg: return "jpg"
        case .png: return "png"
        case .tiff: return "tiff"
        }
    }

    public var utType: UTType {
        switch self {
        case .pdf: return .pdf
        case .jpeg: return .jpeg
        case .png: return .png
        case .tiff: return .tiff
        }
    }
}
