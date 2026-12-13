//
//  PreviewViewController.swift
//  YaNViQuickLook
//
//  Created by mackonsti@outlook.com on 7/3/2026.
//

import Cocoa
import QuickLookUI

// Space kept between the right edge of the text and the window edge or scrollbar
private let contentRightMargin: CGFloat = 4  // points

class PreviewViewController: NSViewController, QLPreviewingController {

    @IBOutlet var textView: NSTextView!

    // Size of the text of the file being previewed, in points
    private var documentSize = NSSize.zero

    override func viewDidLoad() {
        super.viewDidLoad()

        // Set the view properties
        textView.isEditable = false
        textView.isSelectable = false
        textView.isRichText = false

        textView.usesFontPanel = false
        textView.usesFindBar = false
        textView.allowsUndo = false

        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true

        textView.textContainer?.lineBreakMode = .byClipping
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.heightTracksTextView = false

        textView.drawsBackground = true
        textView.backgroundColor = .white
        textView.textColor = .black

        textView.layoutManager?.usesFontLeading = false
        print("YaNVi QuickLook view did load")
    }

    /*
     Width of the panel for a given height of it: the text and its right margin,
     plus the scrollbar when the text is taller than the panel.
     For 80 columns: 720 text + contentRightMargin, + 11 scrollbar.
     */
    private func panelWidth(forHeight height: CGFloat) -> CGFloat {
        let width = documentSize.width + contentRightMargin

        guard documentSize.height > height else { return width }
        return width + SharedCode.scrollerWidth
    }

    // Quick Look chooses the final size of the panel, which may be shorter than
    // requested; the width is then requested again to make room for the scrollbar
    override func viewDidLayout() {
        super.viewDidLayout()

        guard documentSize != .zero else { return }

        let width = panelWidth(forHeight: view.bounds.height)

        if abs(preferredContentSize.width - width) > 0.5 {
            preferredContentSize = NSSize(width: width, height: preferredContentSize.height)
        }
    }

    func preparePreviewOfFile(at url: URL) async throws {

        print("\nQuickLook extension loaded for:", url.lastPathComponent)

        // Ensure the bundled DOS font is available
        SharedCode.registerFonts()

        // Fallback to the system's default monospace font if the DOS font fails
        let nfoFont = NSFont(name: SharedCode.nfoFontName, size: SharedCode.nfoFontSize)
            ?? NSFont.monospacedSystemFont(ofSize: SharedCode.nfoFontSize, weight: .regular)

        // Read and parse away from the main thread. A file that is too large or
        // unreadable throws, and macOS then shows "Preview not available"
        let (parsed, nfoContents) = try await Task.detached(priority: .userInitiated) {

            let parsed = SharedCode.nfoTrimming(text: try SharedCode.readNFO(at: url))
            var contents = parsed.lines.joined(separator: "\n")

            if parsed.isTruncated {
                contents += "\n" + SharedCode.banner("Preview limited to the first \(SharedCode.maxLines) lines", width: parsed.maxLineLength)
            }
            return (parsed, contents)

        }.value

        let originalLineCount = parsed.originalLineCount
        let finalLineCount = parsed.lines.count + (parsed.isTruncated ? 1 : 0)
        let longestLine = parsed.maxLineLength

        print("NFO count: \(originalLineCount) lines became \(finalLineCount) @ maximum \(longestLine) chars" )

        // Configure text view, lifting the size cap set in the XIB
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.font = nfoFont
        textView.string = nfoContents

        guard let layoutManager = textView.layoutManager,
              let container = textView.textContainer,
              let scrollView = textView.enclosingScrollView else { return }

        // Same width rule as the application: the longest line of the file
        documentSize = SharedCode.textSize(columns: longestLine, rows: finalLineCount,
                                           font: nfoFont, layoutManager: layoutManager)

        print("View metrics: \(documentSize.width) x \(documentSize.height) pixels")

        // Disable wrapping, with no margin around the text
        container.containerSize = documentSize
        textView.textContainerInset = .zero
        SharedCode.configureScroller(of: scrollView)

        // Follow the Inverse Colours setting of the application, read-only
        let inverse = UserDefaults(suiteName: SharedCode.settingsName)?.bool(forKey: SharedCode.inverseColoursKey) ?? false
        textView.backgroundColor = inverse ? .black : .white
        textView.textColor = inverse ? .white : .black
        scrollView.backgroundColor = textView.backgroundColor

        // Request a panel no taller than the screen; longer files are scrolled
        let screenHeight = NSScreen.main?.visibleFrame.height ?? .greatestFiniteMagnitude
        let panelHeight = min(documentSize.height, screenHeight)

        self.preferredContentSize = NSSize(width: panelWidth(forHeight: panelHeight), height: panelHeight)

        // Lay out every line before sizing: estimated heights leave blank space
        layoutManager.ensureLayout(for: container)
        textView.sizeToFit()

        print("Unicode characters count: file \(nfoContents.count) ≠ view: \(textView.string.count)")
    }
}
