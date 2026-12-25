#if DEBUG
import AppKit
import SwiftUI
import YakamozNetwork

/// Draws the snapshot scenes into PNG files and prints their accessibility text.
///
/// `make snapshots` starts the app with `--snapshots <folder>`. No window appears, and the
/// app opens no store and no connection.
@MainActor
enum SnapshotMode {
    static var folder: URL? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--snapshots"), index + 1 < arguments.count else { return nil }
        return URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
    }

    static func start(_ folder: URL) -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited)
        Task {
            do {
                try await run(into: folder)
                exit(0)
            } catch {
                print("snapshots failed: \(error)")
                exit(1)
            }
        }
        NSApp.run()
        exit(1)
    }

    private static func run(into folder: URL) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // SwiftUI builds its accessibility tree only for an assistive client.
        NSApp.perform(Selector(("accessibilitySetValue:forAttribute:")), with: true, with: "AXEnhancedUserInterface")
        for scene in SnapshotScene.all {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let name = scene.name + (appearance == .aqua ? "-light" : "-dark")
                let (image, text) = try await draw(scene, appearance: appearance)
                try image.write(to: folder.appendingPathComponent("\(name).png"))
                if appearance == .aqua {
                    try text.write(to: folder.appendingPathComponent("\(scene.name).txt"), atomically: true, encoding: .utf8)
                }
                print("snapshot \(name)")
            }
        }
    }

    private static func draw(_ scene: SnapshotScene, appearance: NSAppearance.Name) async throws -> (Data, String) {
        let view = NSHostingView(rootView: await scene.view().background(Color(nsColor: .windowBackgroundColor)))
        view.frame = NSRect(origin: .zero, size: scene.size)
        // A window that is never shown still gives the view its appearance and layout.
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = view
        // `.task` and `ScrollView` need turns of the main run loop.
        try await Task.sleep(for: .milliseconds(700))
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw CocoaError(.fileWriteUnknown) }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        var lines: [String] = []
        describe(view, depth: 0, into: &lines)
        window.close()
        return (png, lines.joined(separator: "\n") + "\n")
    }

    /// SwiftUI's accessibility nodes answer these selectors, but they do not adopt the Swift
    /// protocol `NSAccessibilityProtocol`, so a cast to it fails.
    private static func describe(_ element: NSObject, depth: Int, into lines: inout [String]) {
        func value(_ name: String) -> Any? {
            let selector = NSSelectorFromString(name)
            return element.responds(to: selector) ? element.perform(selector)?.takeUnretainedValue() : nil
        }
        guard depth < 60 else { return }
        let text = ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"]
            .compactMap { value($0) as? String }.filter { !$0.isEmpty }
        if !text.isEmpty { lines.append("\(value("accessibilityRole") as? String ?? "?"): \(text.joined(separator: " | "))") }
        // A `List` in a hidden window offers no rows, so read the row views.
        let children = (element as? NSTableView)?.subviews ?? value("accessibilityChildren") as? [Any] ?? []
        for case let child as NSObject in children {
            describe(child, depth: depth + 1, into: &lines)
        }
    }
}
#endif
