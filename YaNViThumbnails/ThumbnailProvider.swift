//
//  ThumbnailProvider.swift
//  YaNViThumbnails
//
//  Created by mackonsti@outlook.com on 25/4/2026.
//

import QuickLookThumbnailing
import AppKit
import CoreText

class ThumbnailProvider: QLThumbnailProvider {

    // REMINDER: Bundled font defined in SharedCode.swift

    override func provideThumbnail(for request: QLFileThumbnailRequest, _ handler: @escaping (QLThumbnailReply?, Error?) -> Void) {

        // Register bundled font using shared code
        SharedCode.registerFonts()

        // Check if the font actually loaded, otherwise quit thumbnail renderer
        if NSFont(name: SharedCode.nfoFontName, size: SharedCode.nfoFontSize) == nil {
            handler(nil, nil)
            return
        }

        // Get requested thumbnail size
        let maxThumSize = request.maximumSize

        // Calculate a document-like aspect ratio (A4, US Letter or US Legal):
        // By providing a thumbnail with a document aspect ratio, we signal to macOS
        // that this is a "Document" type, which helps trigger the "Page" decoration
        //
        // let A4Ratio: CGFloat = 1.0 / 1.414
        // let legalRatio: CGFloat = 8.5 / 14.0
        let letterRatio: CGFloat = 8.5 / 11.0

        var width = maxThumSize.width
        var height = width / letterRatio

        // Ensure the calculated dimensions stay within the system's requested maximum size
        if height > maxThumSize.height {
            height = maxThumSize.height
            width = height * letterRatio
        }

        // Define the thumbnail rendered image size
        let size = CGSize(width: width, height: height)

        // Read the file before creating the reply: a file that is too large or
        // unreadable falls back to the default file icon
        guard let text = try? SharedCode.readNFO(at: request.fileURL) else {
            handler(nil, nil)
            return
        }

        // A generous line limit, enough to reach the bottom of the Finder icon
        // even when a wide file is zoomed out microscopically
        let parsed = SharedCode.nfoTrimming(text: text, lineLimit: 500)

        if parsed.lines.allSatisfy({ $0.isEmpty }) {
            handler(nil, nil)
            return
        }

        // Create the reply object with the defined document-shaped size where
        // we use the context-based initializer to draw our text content manually
        let reply = QLThumbnailReply(contextSize: size) { context in

            // Fill background with paper white (base icon canvas)
            context.setFillColor(NSColor.white.cgColor)
            context.fill(CGRect(origin: .zero, size: size))

            // Define drawing rectangle (use ~99% of width and height)
            let insetX = size.width * 0.005
            let insetY = size.height * 0.005
            let drawRect = CGRect(x: insetX, y: insetY, width: size.width * 0.99, height: size.height * 0.99)

            // The page is laid out at the font's native size, where every row is
            // exactly one glyph cell, and then scaled as a whole to fit the icon
            let font = CTFontCreateWithName(SharedCode.nfoFontName as CFString, SharedCode.nfoFontSize, nil)

            // Measure one character width
            let sample = NSAttributedString(string: "M", attributes: [.font: font])
            let charWidth = CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(sample), nil, nil, nil))

            let ascent = CTFontGetAscent(font)
            let lineHeight = ceil(ascent + CTFontGetDescent(font))

            // Use the file's natural width, so the text stretches to the edges
            // of the icon; the small minimum only guards empty-looking files
            let columns = max(parsed.maxLineLength, SharedCode.minColumns)
            let pageWidth = CGFloat(columns) * charWidth
            let scale = drawRect.width / pageWidth

            // Page height in native units, and the number of rows that reach its end
            let pageHeight = ceil(drawRect.height / scale)
            let visibleRows = min(Int(ceil(pageHeight / lineHeight)), parsed.lines.count)

            // Scaling glyph by glyph leaves faint seams between block characters,
            // so the page is first drawn into a bitmap at a whole multiple of the
            // native size (covering the pixels of the icon), then shrunk in one go.
            // Very wide files are limited to a bitmap that stays small in memory
            let targetWidth = drawRect.width * abs(context.ctm.a)
            let pixelScale = min(max(1, ceil(targetWidth / pageWidth)), 4096 / pageWidth)

            guard let page = CGContext(data: nil,
                                       width: Int(ceil(pageWidth * pixelScale)),
                                       height: Int(ceil(pageHeight * pixelScale)),
                                       bitsPerComponent: 8,
                                       bytesPerRow: 0,
                                       space: CGColorSpaceCreateDeviceGray(),
                                       bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }

            page.setFillColor(NSColor.white.cgColor)
            page.fill(CGRect(x: 0, y: 0, width: page.width, height: page.height))
            page.scaleBy(x: pixelScale, y: pixelScale)

            // Prepare CoreText attributes
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.black.cgColor
            ]

            // Draw lines top-down (truncate vertically)
            for row in 0..<visibleRows {

                let attrString = NSAttributedString(string: parsed.lines[row], attributes: attributes)

                page.textPosition = CGPoint(x: 0, y: pageHeight - ascent - CGFloat(row) * lineHeight)
                CTLineDraw(CTLineCreateWithAttributedString(attrString), page)
            }

            guard let image = page.makeImage() else { return false }

            // Place the page against the top edge of the drawing rectangle
            context.saveGState()
            context.clip(to: drawRect)
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: drawRect.minX,
                                           y: drawRect.maxY - pageHeight * scale,
                                           width: drawRect.width,
                                           height: pageHeight * scale))

            // Restore context and return
            context.restoreGState()
            return true
        }

        // Return reply with the render
        handler(reply, nil)
    }
}
