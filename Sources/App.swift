import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct BlurGrainApp: App {
    @StateObject private var model = Model()

    var body: some Scene {
        WindowGroup("Blur Grain") {
            ContentView(model: model)
                .frame(minWidth: 520, minHeight: 600)
        }
        .defaultSize(width: 720, height: 780)
        .commands {
            // Replaces the stock Cut/Copy/Paste items (nothing in this app is editable text).
            CommandGroup(replacing: .pasteboard) {
                Button("Copy Image") { model.copyToClipboard() }
                    .keyboardShortcut("c")
                    .disabled(!model.hasImage)
            }
        }
    }
}

@MainActor
final class Model: ObservableObject {
    @Published var settings = Settings() { didSet { schedulePreview() } }
    @Published private(set) var preview: CGImage?
    @Published private(set) var fileName: String?
    @Published var errorMessage: String?
    @Published private(set) var isSaving = false
    /// True for a moment after the image lands on the clipboard; drives the green "Copied" overlay.
    @Published private(set) var showCopied = false
    private var copiedToken = 0

    private var original: CIImage?          // full resolution
    private var previewSource: CIImage?     // downscaled for fast preview
    private var sourceURL: URL?
    private var generation = 0
    private let queue = DispatchQueue(label: "preview", qos: .userInitiated)

    var hasImage: Bool { original != nil }

    func load(_ url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let image = Processor.load(url) else {
            errorMessage = "Couldn't read “\(url.lastPathComponent)” as an image."
            return
        }
        original = image
        previewSource = Processor.downscaled(image, maxSide: Processor.referenceSide)
        sourceURL = url
        fileName = url.lastPathComponent
        schedulePreview()
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { load(url) }
    }

    private func schedulePreview() {
        guard let source = previewSource else { return }
        generation += 1
        let mine = generation
        let settings = settings
        queue.async { [weak self] in
            let rendered = Processor.cgImage(Processor.render(source, settings: settings))
            DispatchQueue.main.async {
                // Drop stale results: only the latest request may update the preview.
                guard let self, self.generation == mine else { return }
                self.preview = rendered
            }
        }
    }

    /// Renders the full-resolution result and puts it on the general pasteboard (PNG + TIFF).
    func copyToClipboard() {
        guard let original else { return }
        let settings = settings
        queue.async { [weak self] in
            let rendered = Processor.render(original, settings: settings)
            let png = Processor.encode(rendered, as: .png)
            let tiff = Processor.cgImage(rendered).flatMap { NSBitmapImageRep(cgImage: $0).tiffRepresentation }
            DispatchQueue.main.async {
                guard let png else { self?.errorMessage = "Couldn't encode the image for the clipboard."; return }
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setData(png, forType: .png)
                if let tiff { pasteboard.setData(tiff, forType: .tiff) }
                self?.flashCopied()
            }
        }
    }

    private func flashCopied() {
        copiedToken += 1
        let mine = copiedToken
        withAnimation(.easeOut(duration: 0.15)) { showCopied = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            // A newer copy restarts the timer; only the latest one may hide the overlay.
            guard let self, self.copiedToken == mine else { return }
            withAnimation(.easeIn(duration: 0.35)) { self.showCopied = false }
        }
    }

    func save() {
        guard let original, let sourceURL else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.canCreateDirectories = true
        panel.directoryURL = sourceURL.deletingLastPathComponent()
        panel.nameFieldStringValue = sourceURL.deletingPathExtension().lastPathComponent + "-blur.png"
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        let type: UTType = ["jpg", "jpeg"].contains(destination.pathExtension.lowercased()) ? .jpeg : .png
        let settings = settings
        isSaving = true
        queue.async { [weak self] in
            let data = Processor.encode(Processor.render(original, settings: settings), as: type)
            var failure: String?
            if let data {
                do { try data.write(to: destination, options: .atomic) } catch { failure = error.localizedDescription }
            } else {
                failure = "Couldn't encode the image."
            }
            DispatchQueue.main.async {
                self?.isSaving = false
                if let failure { self?.errorMessage = "Save failed: \(failure)" }
            }
        }
    }
}

struct ContentView: View {
    @ObservedObject var model: Model
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 16) {
            dropArea
            controls
        }
        .padding(20)
        .alert("Something went wrong", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var dropArea: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(isTargeted ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.08))
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(isTargeted ? Color.accentColor : Color.secondary.opacity(0.5),
                              style: StrokeStyle(lineWidth: 2, dash: model.hasImage ? [] : [8, 6]))

            if let preview = model.preview {
                Image(decorative: preview, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(8)
            } else if model.hasImage {
                ProgressView()
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 44))
                    Text("Drop an image here")
                        .font(.title3)
                    Text("or click to choose a file")
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay { copiedOverlay }
        .contentShape(Rectangle())
        .onTapGesture { if !model.hasImage { model.chooseFile() } }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            model.load(url)
            return true
        } isTargeted: { isTargeted = $0 }
    }

    /// Green wash + outline over the whole drop area, with a "Copied" badge in the middle.
    private var copiedOverlay: some View {
        let green = Color.green   // shared by the outline and the pill text so they always match
        return ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(green.opacity(0.18))
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(green, lineWidth: 3)
            // Opaque (not a translucent material) so the green wash and the image behind can't
            // tint it.
            Label("Copied", systemImage: "checkmark.circle.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(green)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(Capsule().fill(.white))
                .shadow(color: .black.opacity(0.3), radius: 8, y: 2)
        }
        .opacity(model.showCopied ? 1 : 0)
        .allowsHitTesting(false)
    }

    private var controls: some View {
        VStack(spacing: 12) {
            sliderRow("Blur", value: $model.settings.blur)
            sliderRow("Grain", value: $model.settings.grain)
            HStack {
                Text(model.fileName ?? "No image loaded")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("Choose…") { model.chooseFile() }
                Button("Save…") { model.save() }
                    .keyboardShortcut("s")
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.hasImage || model.isSaving)
            }
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title)
                .frame(width: 50, alignment: .leading)
            Slider(value: value, in: 0...1)
            Text("\(Int((value.wrappedValue * 100).rounded()))")
                .monospacedDigit()
                .frame(width: 32, alignment: .trailing)
        }
    }
}
