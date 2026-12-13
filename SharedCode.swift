//
//  SharedCode.swift
//  YaNVi
//
//  Created by mackonsti@outlook.com on 06/06/2026.
//

import Cocoa

// Columns between two tab stops: 8 is the DOS default, change here if needed
private let tabWidth = 8

struct SharedCode {
    static let nfoFontName: String = "MorePerfectDOSVGA"
    static let nfoFontSize: CGFloat = 16

    // Limits applied when opening and displaying a file
    static let maxFileSize = 2_097_152      // 2 MB
    static let maxLines = 10_000            // Longer files are truncated
    static let minColumns = 20              // Narrowest layout visible
    static let minRows = 10                 // Shortest layout visible

    // Settings written by the application and read by the Quick Look plugin;
    // the name also appears in the entitlements of both
    static let settingsName = "com.mackonsti.YaNVi.shared"
    static let inverseColoursKey = "InverseColours"

    // --------------------------------------------------------------------
    // FUNCTION 1: - Font Registration
    // --------------------------------------------------------------------

    /*
     NFO files rely on a DOS-style fixed-width font for correct rendering
     of ASCII / ANSI art. YaNVi bundles MorePerfectDOSVGA for this purpose.

     Modern versions of macOS do NOT automatically register fonts that are
     included inside the application bundle. If we do nothing, a call like:

       NSFont(name:size:)

     would return nil because the system does not yet know about the font.

     Therefore we manually register the fonts at application startup using
     CoreText's CTFontManagerRegisterFontsForURL().

     This function:
     1. Looks up the font inside the application bundle
     2. Registers it for the current process
     3. Prints debug information to the console
     */

    static func registerFonts() {

        // If font already exists in system (PostScript name) skip registration
        if NSFont(name: nfoFontName, size: nfoFontSize) != nil {
            print("Font already available:", nfoFontName)
            return
        }

        // Locate the font file inside the application bundle
        guard let fontURL = Bundle.main.url(forResource: nfoFontName, withExtension: "ttf") else {
            print("Font not found in bundle:", nfoFontName)
            return
        }

        var error: Unmanaged<CFError>?

        // Register the font with the CoreText font manager
        if CTFontManagerRegisterFontsForURL(fontURL as CFURL, .process, &error) {
            print("Registered font:", nfoFontName)
        } else {
            print("Font registration failed:", error?.takeRetainedValue().localizedDescription ?? "unknown")
        }
    }

    // --------------------------------------------------------------------
    // FUNCTION 2: - File Encoding
    // --------------------------------------------------------------------

    /*
     NFO files are traditionally encoded using DOS Codepage 437.
     Swift provides a built-in encoding for this: String.Encoding.dosCP437
     */

    static func nfoEncoding() -> String.Encoding {

        let cfEncoding = CFStringConvertWindowsCodepageToEncoding(437)

        // Fallback encoding just in case CP437 is not detected
        guard cfEncoding != kCFStringEncodingInvalidId else { return .isoLatin1 }

        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
    }

    // --------------------------------------------------------------------
    // FUNCTION 3: - Window Layout (Shared)
    // --------------------------------------------------------------------

    // Width of the thin, always-visible style of scrollbar (11 points)
    static var scrollerWidth: CGFloat {
        NSScroller.scrollerWidth(for: .small, scrollerStyle: .legacy)
    }

    /*
     Thin scrollbar that takes its own space beside the text, whatever the
     macOS "Show scroll bars" setting is, and hides when everything fits.
     */
    static func configureScroller(of scrollView: NSScrollView) {
        scrollView.scrollerStyle = .legacy
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.verticalScroller?.controlSize = .small
        scrollView.tile()
    }

    /*
     Size of the text in points: columns x glyph advance, rows x line height.
     Both are measured with the font in use, which is MorePerfectDOSVGA at
     16 pt (9 x 16 points per character), or the fallback font if it is missing.
     */
    static func textSize(columns: Int, rows: Int, font: NSFont, layoutManager: NSLayoutManager) -> NSSize {
        let glyphWidth = "M".size(withAttributes: [.font: font]).width
        let lineHeight = ceil(layoutManager.defaultLineHeight(for: font))

        return NSSize(width: ceil(CGFloat(max(columns, minColumns)) * glyphWidth),
                      height: CGFloat(max(rows, minRows)) * lineHeight)
    }

    // --------------------------------------------------------------------
    // FUNCTION 4: - File Reading
    // --------------------------------------------------------------------

    enum NFOError: Error {
        case fileTooLarge
        case unreadableText
    }

    /*
     Reads an NFO file, refusing anything above maxFileSize.

     The limit is applied to the bytes actually read rather than to the file
     attributes, which would report the size of a symlink, not of its target.
     */

    static func readNFO(at url: URL) throws -> String {

        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var data = Data()

        // Read one byte past the limit, which is enough to know it was exceeded
        while data.count <= maxFileSize {
            guard let chunk = try handle.read(upToCount: maxFileSize + 1 - data.count), !chunk.isEmpty else { break }
            data.append(chunk)
        }

        guard data.count <= maxFileSize else { throw NFOError.fileTooLarge }
        guard let text = String(data: data, encoding: nfoEncoding()) else { throw NFOError.unreadableText }

        return text
    }

    // --------------------------------------------------------------------
    // FUNCTION 5: - Text Parsing & Trimming
    // --------------------------------------------------------------------

    /*
     Parses the raw NFO string data and prepares it for monospace rendering.

     This function:
     1. Normalizes all line endings via enumeration.
     2. Trims trailing horizontal whitespace from every line.
     3. Expands tabs to DOS tab stops, so that one character is one column.
     4. Removes excess vertical blank lines at the bottom of the document.
     5. Calculates the maximum line width required for UI sizing.

     Returns the cleaned array of lines, the maximum character width, the original
     line count, and a boolean indicating if the document was cut off at the line limit.
     */

    static func nfoTrimming(text: String, lineLimit: Int = maxLines) -> (lines: [String], maxLineLength: Int, originalLineCount: Int, isTruncated: Bool) {

        var lines = [String]()
        var longestLine = 0
        var isTruncated = false

        // Single-pass enumeration to normalize line endings and trim spaces (no Regex overhead)
        text.enumerateLines { line, stop in

            // There is at least one more line than we are allowed to keep
            if lines.count >= lineLimit {
                isTruncated = true
                stop = true
                return
            }

            var trimmed = line[...]

            // Look at very last character and remove it if whitespace and save it back
            while trimmed.last?.isWhitespace == true { trimmed.removeLast() }

            let expanded = expandTabs(trimmed)
            lines.append(expanded)
            longestLine = max(longestLine, expanded.count)
        }

        // Remember the original number of lines before any trimming at the bottom
        let originalLineCount = lines.count

        // Remove all trailing blank lines at the bottom of document except one
        while lines.last?.isEmpty == true { lines.removeLast() }
        lines.append("")

        // Return all four pieces of data
        return (lines, longestLine, originalLineCount, isTruncated)
    }

    // Centres a message in a line of dashes of the given width; a width too
    // narrow to hold any dashes leaves the message on its own
    static func banner(_ message: String, width: Int) -> String {

        let dashes = width - message.count - 2
        guard dashes >= 2 else { return message }

        let left = String(repeating: "-", count: dashes / 2)
        let right = String(repeating: "-", count: dashes - dashes / 2)

        return "\(left) \(message) \(right)"
    }

    // Replaces every tab with the spaces needed to reach the next tab stop
    private static func expandTabs(_ line: Substring) -> String {

        guard line.contains("\t") else { return String(line) }

        var result = ""
        var column = 0

        for character in line {
            if character == "\t" {
                let spaces = tabWidth - column % tabWidth
                result += String(repeating: " ", count: spaces)
                column += spaces
            } else {
                result.append(character)
                column += 1
            }
        }
        return result
    }
}
