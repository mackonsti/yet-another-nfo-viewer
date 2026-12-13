//
//  AppDelegate.swift
//  YaNVi
//
//  Created by mackonsti@outlook.com on 06/03/2026.
//

import Cocoa
import UniformTypeIdentifiers

// Space kept between the right edge of the text and the window edge or scrollbar
private let contentRightMargin: CGFloat = 4  // points

// Page opened by the menu entry "Visit GitHub for Updates…"
private let releasesPage = "https://github.com/mackonsti/yet-another-nfo-viewer/releases"

/*
 ---------------------------------------------------------------------------
 Yet Another NFO Viewer (Swift version)

 This file replaces the original Objective-C AppDelegate implementation.
 Key differences from the original code:

 - Swift ARC replaces manual retain/release memory management
 - NSError patterns replaced by Swift error handling
 - NSString -> Swift String
 - CFString encoding conversion simplified
 - Objective-C selectors replaced by Swift methods
 ---------------------------------------------------------------------------
*/

@main
class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {

    /*
     -----------------------------------------------------------------------
     These outlets are connected to the interface defined in MainMenu.xib.
     They correspond exactly to the original Objective-C IBOutlets.

     nfoWindow   -> main display window
     nfoTextView -> NSTextView used to render NFO ASCII art
     -----------------------------------------------------------------------
     */

    @IBOutlet weak var nfoWindow: NSWindow!
    @IBOutlet var nfoTextView: NSTextView!

    @IBAction func openDocument(_ sender: Any?) {
        print("Menu Open selected")
        openNFOFile()
    }

    @IBAction func printDocument(_ sender: Any?) {
        print("Menu Print selected")

        // Printing defaults of a temporary session
        guard let printInfo = NSPrintInfo.shared.copy() as? NSPrintInfo else { return }

        // Reduce margins (in points) for wide ASCII
        printInfo.leftMargin = 50
        printInfo.rightMargin = 50
        printInfo.topMargin = 50
        printInfo.bottomMargin = 50

        // Pagination
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic
        printInfo.isHorizontallyCentered = true
        printInfo.isVerticallyCentered = false

        // Wide lines are scaled down to fit the width of the paper
        printInfo.orientation = .portrait

        // Set the available printing options
        let operation = NSPrintOperation(view: nfoTextView, printInfo: printInfo)
        operation.printPanel.options = [
            .showsCopies,
            .showsPageRange,
            .showsPaperSize,
            .showsOrientation,
            .showsScaling,
            .showsPreview
        ]

        // Always print black on white, whatever the window shows
        applyColours(inverse: false)
        operation.run()
        applyColours(inverse: inverseColours)
    }

    // --------------------------------------------------------------------
    // Inverse Colours: white on black, remembered for the next launch
    // --------------------------------------------------------------------

    private let settings = UserDefaults(suiteName: SharedCode.settingsName)

    var inverseColours: Bool {
        get { settings?.bool(forKey: SharedCode.inverseColoursKey) ?? false }
        set { settings?.set(newValue, forKey: SharedCode.inverseColoursKey) }
    }

    @IBAction func toggleInverseColours(_ sender: Any?) {
        inverseColours.toggle()
        applyColours(inverse: inverseColours)
    }

    // Opens the releases page in the default browser
    @IBAction func visitGitHubForUpdates(_ sender: Any?) {
        guard let url = URL(string: releasesPage) else { return }
        NSWorkspace.shared.open(url)
    }

    // Shows a tick beside the menu entry while the colours are inverted
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleInverseColours(_:)) {
            menuItem.state = inverseColours ? .on : .off
        }
        return true
    }

    func applyColours(inverse: Bool) {
        let paper: NSColor = inverse ? .black : .white
        let ink: NSColor = inverse ? .white : .black

        nfoTextView.drawsBackground = true
        nfoTextView.backgroundColor = paper
        nfoTextView.textColor = ink

        // Also covers the area below a short text; the scrollbar is left alone
        nfoTextView.enclosingScrollView?.backgroundColor = paper
    }

    // Track whether the app was launched by opening a file
    var hasDroppedFile = false

    // Track whether any file made it to the screen
    var hasShownDocument = false

    // Size of the text of the file on screen, in points
    var documentSize = NSSize.zero

    // Window padding constants (same values as original project)
    let horizontalWindowPadding: CGFloat = 20
    let verticalWindowPadding: CGFloat = 40

    // --------------------------------------------------------------------
    // SECTION 1: - File Open Dialog
    // --------------------------------------------------------------------

    /*
     Opens the file selection dialog allowing the user to pick an NFO file.
     */

    func openNFOFile() {

        print("Opening file dialog")

        let openPanel = NSOpenPanel()

        // Since com.mackonsti.scene.document is already declared in Info.plist
        // under ExportedTypeDeclarations, this is the correct and safe method
        let sceneDocument = UTType(exportedAs: "com.mackonsti.scene.document")

        openPanel.allowedContentTypes = [sceneDocument]
        openPanel.allowsMultipleSelection = false
        openPanel.canChooseFiles = true
        openPanel.resolvesAliases = true
        openPanel.message = NSLocalizedString("OPEN_SELECT_FILE", comment: "")

        if openPanel.runModal() == .OK, let url = openPanel.url {

            // Add file to "Open Recent"
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
            showNFOContentsWindow(url)
            quitIfNothingShown()

        } else {

            print("No NFO file selected")
            NSApp.terminate(self)
        }
    }

    // --------------------------------------------------------------------
    // SECTION 2: - Display NFO Window
    // --------------------------------------------------------------------

    /*
     Reads the file contents and displays them inside the NSTextView.
     */

    func showNFOContentsWindow(_ url: URL) {

        print("Imported \(url)")

        // Read NFO file contents using CP437 encoding
        let nfoInput: String
        do {
            nfoInput = try SharedCode.readNFO(at: url)
        } catch {
            print("Unable to read file: ", url.lastPathComponent, error)

            let infoKey: String
            if case SharedCode.NFOError.fileTooLarge = error {
                infoKey = "FILE_TOO_LARGE_INFO"
            } else {
                infoKey = "FILE_READ_ERROR_INFO"
            }

            // Display a native warning
            let alert = NSAlert()

            alert.alertStyle = .warning
            alert.messageText = NSLocalizedString("FILE_READ_ERROR_TITLE", comment: "")
            alert.informativeText = String(format: NSLocalizedString(infoKey, comment: ""), url.lastPathComponent)
            alert.runModal()

            return
        }

        // Parse, trim and re-join into a single string for the NSTextView coming next
        let parsed = SharedCode.nfoTrimming(text: nfoInput)
        var nfoContents = parsed.lines.joined(separator: "\n")

        // Tell the reader that the document continues beyond what is shown
        if parsed.isTruncated {
            let note = String(format: NSLocalizedString("FILE_TRUNCATED_NOTE", comment: ""), SharedCode.maxLines)
            nfoContents += "\n" + SharedCode.banner(note, width: parsed.maxLineLength)
        }

        let originalLineCount = parsed.originalLineCount
        let finalLineCount = parsed.lines.count + (parsed.isTruncated ? 1 : 0)
        let longestLine = parsed.maxLineLength

        print("NFO count: \(originalLineCount) lines became \(finalLineCount) @ maximum \(longestLine) chars")

        // Fallback to the system's default monospace font if the DOS font fails
        let nfoFont = NSFont(name: SharedCode.nfoFontName, size: SharedCode.nfoFontSize)
            ?? NSFont.monospacedSystemFont(ofSize: SharedCode.nfoFontSize, weight: .regular)

        // Configure text view
        nfoTextView.font = nfoFont
        nfoTextView.string = nfoContents

        // No font panel, and no extra font leading, so that rows of block and
        // line-drawing characters touch each other as they did in DOS text mode
        nfoTextView.usesFontPanel = false
        nfoTextView.layoutManager?.usesFontLeading = false

        /*
         Disable ligatures and ensure fixed glyph rendering.
         ASCII NFO artwork assumes that each character is rendered
         independently with a fixed advance width. Ligatures (where
         multiple characters combine into a single glyph) would break
         alignment, so we explicitly disable them.
        */

        let utf16Length = (nfoTextView.string as NSString).length
        nfoTextView.textStorage?.addAttribute(
            .ligature,
            value: 0,
            range: NSRange(location: 0, length:utf16Length)
        )

        // Lift the size cap set in the XIB, which cut off long files;
        // the length of a document is limited by SharedCode.maxLines instead
        nfoTextView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

        // Disable wrapping (important for NFO)
        nfoTextView.isHorizontallyResizable = false
        nfoTextView.isVerticallyResizable = true

        // NFO viewer basic behaviour
        nfoTextView.isEditable = false
        nfoTextView.isSelectable = true
        nfoTextView.allowsUndo = false

        nfoTextView.isContinuousSpellCheckingEnabled = false
        nfoTextView.isGrammarCheckingEnabled = false

        nfoTextView.textContainer?.widthTracksTextView = false
        nfoTextView.textContainer?.heightTracksTextView = false
        nfoTextView.textContainer?.lineBreakMode = .byClipping
        nfoTextView.textContainer?.lineFragmentPadding = 0
        nfoTextView.textContainerInset = .zero

        applyColours(inverse: inverseColours)

        // Calculate window size required for the ASCII art
        sizeForWindowDrawing(longestLine: longestLine, numberOfLines: finalLineCount, font: nfoFont)

        // Start at the top, not where the previous file was left scrolled
        nfoTextView.scroll(.zero)

        // Window configuration
        nfoWindow.title = url.lastPathComponent
        nfoWindow.isMovableByWindowBackground = true

        nfoWindow.standardWindowButton(.miniaturizeButton)?.isHidden = true
        nfoWindow.standardWindowButton(.zoomButton)?.isHidden = true

        // Now show the window!
        nfoWindow.makeKeyAndOrderFront(self)
        hasShownDocument = true
    }

    // Without a document there is no window to close, so the application
    // would otherwise stay running with nothing on screen
    func quitIfNothingShown() {
        if !hasShownDocument {
            NSApp.terminate(self)
        }
    }

    // --------------------------------------------------------------------
    // SECTION 3: - Dynamic Window Sizing
    // --------------------------------------------------------------------

    /*
     Calculates the window size from the number of columns and rows,
     using the character size of the font (see SharedCode.textSize).

     The window is as wide as the longest line plus contentRightMargin,
     and the scrollbar only when the text is taller than the window.
     */

    func sizeForWindowDrawing(longestLine: Int, numberOfLines: Int, font: NSFont) {

        // Avoid a theoretical crash if macOS reports no main screen
        guard let visibleScreen = NSScreen.main?.visibleFrame,
              let layoutManager = nfoTextView.layoutManager,
              let container = nfoTextView.textContainer else { return }

        documentSize = SharedCode.textSize(columns: longestLine, rows: numberOfLines,
                                           font: font, layoutManager: layoutManager)

        // Screen limit: the tallest content that fits below the title bar
        var windowHeight = documentSize.height

        if windowHeight > nfoWindow.contentRect(forFrameRect: visibleScreen).height {
            windowHeight = visibleScreen.height - verticalWindowPadding
        }

        let windowSize = NSSize(width: contentWidth(forHeight: windowHeight), height: ceil(windowHeight))

        container.containerSize = documentSize
        layoutManager.ensureLayout(for: container)

        // Limits apply to the content area, so the title bar is not counted
        nfoWindow.contentMinSize.height = windowSize.height / 2
        nfoWindow.contentMaxSize.height = CGFloat.greatestFiniteMagnitude
        lockWindowWidth(windowSize.width)

        nfoWindow.setContentSize(windowSize)
        nfoTextView.sizeToFit()
        nfoWindow.center()
    }

    // Width of the window content for a given height of it
    func contentWidth(forHeight height: CGFloat) -> CGFloat {

        var width = documentSize.width + contentRightMargin

        // Reserve exactly the scrollbar, and only when it will be shown
        if documentSize.height > height {
            width += SharedCode.scrollerWidth
        }

        // Screen limit for very wide files
        if let visibleScreen = NSScreen.main?.visibleFrame, width > visibleScreen.width {
            width = visibleScreen.width - horizontalWindowPadding
        }

        return width
    }

    // Equal minimum and maximum widths leave only vertical resizing to the user
    func lockWindowWidth(_ width: CGFloat) {
        nfoWindow.contentMinSize.width = width
        nfoWindow.contentMaxSize.width = width
    }

    // Resizing the window taller or shorter shows or hides the scrollbar,
    // so the width follows to keep the text exactly filling the window
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {

        let content = sender.contentRect(forFrameRect: NSRect(origin: .zero, size: frameSize))
        let size = NSSize(width: contentWidth(forHeight: content.height), height: content.height)
        lockWindowWidth(size.width)

        return sender.frameRect(forContentRect: NSRect(origin: .zero, size: size)).size
    }

    // --------------------------------------------------------------------
    // SECTION 4: - Application Lifecycle
    // --------------------------------------------------------------------

    func applicationWillFinishLaunching(_ notification: Notification) {
        print("Application will finish launching")
        hasDroppedFile = false
        SharedCode.registerFonts()

        nfoWindow.delegate = self
        configureScrollbar()

        // macOS resets the style of scrollbars when the user changes the
        // setting or connects a mouse, so it has to be applied again
        NotificationCenter.default.addObserver(forName: NSScroller.preferredScrollerStyleDidChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.async { self?.configureScrollbar() }
        }
    }

    func configureScrollbar() {
        if let scrollView = nfoTextView.enclosingScrollView {
            SharedCode.configureScroller(of: scrollView)
            applyColours(inverse: inverseColours)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        print("Application finished launching")
        print("Current system language or region:", Locale.preferredLanguages)
        print("Bundle preferred localizations:", Bundle.main.preferredLocalizations)
        print("Bundle localizations available:", Bundle.main.localizations)
        print("Development localization:", Bundle.main.developmentLocalization ?? "none")
    }

    // Called when the application is launched without a document
    // We present the Open dialog instead of creating an empty window
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {

        if !hasDroppedFile {
            openNFOFile()
        }
        return false
    }

    //Called when user opens a file via Finder or drags-and-drops it
    func application(_ application: NSApplication, open urls: [URL]) {

        hasDroppedFile = true

        for url in urls {
            print("Received \(url)")
            showNFOContentsWindow(url)

            // Add file to "Open Recent"
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
        }

        quitIfNothingShown()
    }

    // Opt-in to secure state restoration to silence macOS warnings
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        return true
    }

    // Quit the application after its window is closed
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {

        print("Application terminating after window close")
        return true
    }
}
