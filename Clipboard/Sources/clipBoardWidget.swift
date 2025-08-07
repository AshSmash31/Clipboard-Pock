//
//  clipBoardWidget.swift
//  Clipboard
//
//  Created by Akshat Nair on 7/25/25.
//
//

import Foundation
import AppKit
import PockKit
import SwiftUI

/// A clipboard entry with stable identity.
struct ClipboardEntry: Identifiable, Codable {
    let id: UUID
    let text: String?
    let imageBase64: String?

    init(text: String?, image: NSImage?) {
        self.id = UUID()
        self.text = text
        if let img = image, let data = img.tiffRepresentation {
            self.imageBase64 = data.base64EncodedString()
        } else {
            self.imageBase64 = nil
        }
    }

    var image: NSImage? {
        guard let base64 = imageBase64,
              let data = Data(base64Encoded: base64) else { return nil }
        return NSImage(data: data)
    }
}

class clipBoardWidget: PKWidget, ObservableObject {

    static var identifier: String = "com.ash31.Clipboard"
    var customizationLabel: String = "Clipboard"
    var view: NSView!
    @Published var clipboardHistory: [ClipboardEntry] = []

    // Keep a reference to the panel
    private var clipboardPanel: NSPanel?

    private var saveFileURL: URL {
        let supportDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = supportDir.appendingPathComponent("PockClipboard", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("clipboard.json")
    }

    fileprivate func saveClipboardHistory() {
        let trimmed = Array(clipboardHistory.prefix(20))
        do {
            let data = try JSONEncoder().encode(trimmed)
            try data.write(to: saveFileURL)
        } catch {
            NSLog("[ClipboardWidget] Failed to save clipboard history: \(error)")
        }
    }

    private func loadClipboardHistory() {
        do {
            let data = try Data(contentsOf: saveFileURL)
            let decoded = try JSONDecoder().decode([ClipboardEntry].self, from: data)
            self.clipboardHistory = decoded
        } catch {
            NSLog("[ClipboardWidget] No previous clipboard history or failed to load: \(error)")
        }
    }

    required init() {
        // Create a button for the Touch Bar using an icon instead of text
        let button = PKButton(
            title: "",
            target: self,
            action: #selector(showClipboardHistory)
        )
        // Assign the icon after init
        if let icon = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil) {
            button.image = icon
        }
        self.view = button

        loadClipboardHistory()
        // Start monitoring clipboard changes
        startMonitoringClipboard()
        // Disable Pock preferences pop-up
//        self.preferenceViewController = nil
    }

    private func startMonitoringClipboard() {
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
            self.updateClipboardHistory()
        }
    }

    private var lastChangeCount = NSPasteboard.general.changeCount

    private func updateClipboardHistory() {
        let pasteboard = NSPasteboard.general
        NSLog("[ClipboardWidget] updateClipboardHistory called, changeCount: \(pasteboard.changeCount)")
        if pasteboard.changeCount != lastChangeCount {
            lastChangeCount = pasteboard.changeCount
            guard let items = pasteboard.pasteboardItems else {
                NSLog("[ClipboardWidget] No pasteboard items found")
                return
            }
            NSLog("[ClipboardWidget] Found \(items.count) pasteboard items")
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                NSLog("[ClipboardWidget] Dispatching history update on main thread")
                for item in items {
                    // Text or URL
                    if let string = item.string(forType: .string) {
                        NSLog("[ClipboardWidget] Inserting text entry: \(string)")
                        self.clipboardHistory.insert(ClipboardEntry(text: string, image: nil), at: 0)
                    } else if let url = item.string(forType: .URL) {
                        NSLog("[ClipboardWidget] Inserting URL entry: \(url)")
                        self.clipboardHistory.insert(ClipboardEntry(text: url, image: nil), at: 0)
                    }
                    // Image detection for TIFF or PNG
                    else if let dataType = item.availableType(from: [.tiff, .png]),
                            let data = item.data(forType: dataType),
                            let image = NSImage(data: data) {
                        NSLog("[ClipboardWidget] Inserting image entry: size=\(image.size)")
                        self.clipboardHistory.insert(ClipboardEntry(text: nil, image: image), at: 0)
                    } else {
                        NSLog("[ClipboardWidget] Inserting unknown content placeholder")
                        self.clipboardHistory.insert(ClipboardEntry(text: "(Unknown content)", image: nil), at: 0)
                    }
                    // Trim history
                    if self.clipboardHistory.count > 20 {
                        NSLog("[ClipboardWidget] Trimming history, current count: \(self.clipboardHistory.count)")
                        self.clipboardHistory.removeLast()
                    }
                }
                self.saveClipboardHistory()
            }
        }
    }

    @objc private func showClipboardHistory() {
        // If panel already exists and is not closed, bring it to front
        if let panel = clipboardPanel, panel.isVisible {
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        } else if let panel = clipboardPanel {
            // If panel exists but was closed, reset reference
            clipboardPanel = nil
        }
        // Create a floating, resizable panel
        let panel = NSPanel(contentRect: .init(x: 100, y: 100, width: 400, height: 300),
                            styleMask: [.titled, .closable, .resizable],
                            backing: .buffered,
                            defer: false)
        panel.title = "Clipboard History"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.minSize = NSSize(width: 300, height: 200)
        panel.maxSize = NSSize(width: 800, height: 600)

        // Embed SwiftUI view
        let hosting = NSHostingController(rootView: ClipboardPanelView(model: self))
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        panel.contentView?.addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.leadingAnchor.constraint(equalTo: panel.contentView!.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: panel.contentView!.trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: panel.contentView!.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: panel.contentView!.bottomAnchor),
        ])

        // Show and store panel
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        clipboardPanel = panel
    }
    
    @objc private func selectClipboardItem(_ sender: NSButton) {
        guard sender.tag < clipboardHistory.count else { return }
        let entry = clipboardHistory[sender.tag]
        // Remove previous detail views
        if let split = clipboardPanel?.contentView?.subviews.compactMap({ $0 as? NSSplitView }).first {
            split.subviews[1].subviews.forEach { $0.removeFromSuperview() }
        }
        // Prepare detail parent view
        guard let detailParent = clipboardPanel?.contentView?
                .subviews.compactMap({ $0 as? NSSplitView }).first?.subviews[1]
        else { return }
        // Display entry
        if let str = entry.text {
            let textView = NSTextView(frame: detailParent.bounds)
            textView.isEditable = false
            textView.string = str
            textView.autoresizingMask = NSView.AutoresizingMask([.width, .height])
            detailParent.addSubview(textView)
        } else if let img = entry.image {
            let imgView = NSImageView(image: img)
            imgView.frame = detailParent.bounds
            imgView.autoresizingMask = NSView.AutoresizingMask([.width, .height])
            detailParent.addSubview(imgView)
        } else {
            let textView = NSTextView(frame: detailParent.bounds)
            textView.isEditable = false
            textView.string = "(Unknown content)"
            textView.autoresizingMask = NSView.AutoresizingMask([.width, .height])
            detailParent.addSubview(textView)
        }
    }

}


// MARK: - SwiftUI Clipboard Panel

private struct ClipboardPanelView: View {
    @ObservedObject var model: clipBoardWidget

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(model.clipboardHistory.enumerated()), id: \.element.id) { idx, entry in
                        ClipboardRowView(entry: entry, index: idx, model: model)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ClipboardRowView: View {
    let entry: ClipboardEntry
    let index: Int
    @ObservedObject var model: clipBoardWidget

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button(action: {
                let pb = NSPasteboard.general
                pb.clearContents()
                if let s = entry.text {
                    pb.setString(s, forType: .string)
                } else if let img = entry.image {
                    pb.writeObjects([img])
                }
                if let i = model.clipboardHistory.firstIndex(where: { $0.id == entry.id }) {
                    _ = model.clipboardHistory.remove(at: i)
                    model.saveClipboardHistory()
                }
            }) {
                Image(systemName: "doc.on.clipboard")
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(BorderlessButtonStyle())

            if let str = entry.text {
                Text(str)
                    .font(.body)
                    .multilineTextAlignment(.leading)
            } else if let img = entry.image {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 50)
            } else {
                Text("(Unknown)")
            }

            Spacer()
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(index.isMultiple(of: 2)
                    ? Color(.windowBackgroundColor)
                    : Color(.controlBackgroundColor))
    }
}
