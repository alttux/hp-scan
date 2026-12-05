import AppKit
import PDFKit

public class PDFGenerator {
    public static func createPDF(from images: [NSImage], dpi: Double = 300.0) -> Data? {
        guard !images.isEmpty else { return nil }
        
        let pdfDoc = PDFDocument()
        
        for (index, image) in images.enumerated() {
            guard let tiffData = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiffData) else {
                continue
            }
            
            let pixelW = Double(bitmap.pixelsWide)
            let pixelH = Double(bitmap.pixelsHigh)
            
            // 72 points per inch
            let ptW = pixelW * (72.0 / dpi)
            let ptH = pixelH * (72.0 / dpi)
            let pageRect = CGRect(x: 0, y: 0, width: ptW, height: ptH)
            
            let pageImage = NSImage(size: pageRect.size)
            pageImage.lockFocus()
            image.draw(in: pageRect, from: NSRect(x: 0, y: 0, width: bitmap.size.width, height: bitmap.size.height), operation: .copy, fraction: 1.0)
            pageImage.unlockFocus()
            
            if let pdfPage = PDFPage(image: pageImage) {
                pdfDoc.insert(pdfPage, at: index)
            }
        }
        
        return pdfDoc.dataRepresentation()
    }
}
