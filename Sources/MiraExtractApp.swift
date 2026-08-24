import SwiftUI
import AppKit
import UniformTypeIdentifiers

@main
struct MiraExtractApp: App {
    var body: some Scene {
        Window("Mira PDF → CSV", id: "main") {
            ContentView()
                .frame(minWidth: 520, minHeight: 460)
        }
        .windowResizability(.contentMinSize)
    }
}

// MARK: - State

enum Stage {
    case idle
    case working(String)
    case loaded(source: URL, result: ParseResult)
    case failed(String)
}

@MainActor
final class Model: ObservableObject {
    @Published var stage: Stage = .idle
    @Published var isTargeted = false
    @Published var savedTo: URL?

    func load(_ url: URL) {
        savedTo = nil
        stage = .working(url.lastPathComponent)
        Task.detached(priority: .userInitiated) {
            do {
                let result = try parseMiraPDF(at: url)
                await MainActor.run { self.stage = .loaded(source: url, result: result) }
            } catch {
                await MainActor.run { self.stage = .failed(error.localizedDescription) }
            }
        }
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a Mira report PDF."
        if panel.runModal() == .OK, let url = panel.url { load(url) }
    }

    func save() {
        guard case .loaded(let source, let result) = stage else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = source.deletingPathExtension().lastPathComponent + ".csv"
        panel.message = "Save the extracted readings as CSV."
        guard panel.runModal() == .OK, let target = panel.url else { return }

        let csv = makeCSV(from: result.samples)
        do {
            // A BOM keeps Excel from mangling the file; Numbers and Sheets ignore it.
            var data = Data([0xEF, 0xBB, 0xBF])
            data.append(csv.data(using: .utf8)!)
            try data.write(to: target, options: .atomic)
            savedTo = target
        } catch {
            stage = .failed("Could not write \(target.lastPathComponent): \(error.localizedDescription)")
        }
    }

    func reset() {
        stage = .idle
        savedTo = nil
    }
}

// MARK: - View

struct ContentView: View {
    @StateObject private var model = Model()

    var body: some View {
        VStack(spacing: 16) {
            dropZone
            detail
        }
        .padding(20)
    }

    private var dropZone: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .foregroundStyle(model.isTargeted ? Color.accentColor : Color.secondary.opacity(0.5))
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(model.isTargeted ? Color.accentColor.opacity(0.08) : Color.clear)
                )

            VStack(spacing: 8) {
                Image(systemName: "doc.badge.arrow.up")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.secondary)
                Text("Drop a Mira report PDF here")
                    .font(.headline)
                Button("Choose PDF…") { model.chooseFile() }
                    .buttonStyle(.link)
            }
        }
        .frame(height: 150)
        .onDrop(of: [.fileURL], isTargeted: $model.isTargeted) { providers in
            guard let provider = providers.first else { return false }
            // Decoding the file-URL data representation is more dependable across
            // drag sources than loadObject(ofClass: URL.self).
            provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                var dropped: URL?
                if let data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    dropped = url
                }
                Task { @MainActor in
                    guard let url = dropped else {
                        model.stage = .failed("Could not read the dropped item. Use “Choose PDF…” instead.")
                        return
                    }
                    guard url.pathExtension.lowercased() == "pdf" else {
                        model.stage = .failed("\(url.lastPathComponent) is not a PDF.")
                        return
                    }
                    model.load(url)
                }
            }
            return true
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch model.stage {
        case .idle:
            VStack(spacing: 6) {
                Text("Reads the report’s **Data recorded** pages and writes one row per test: date, time, FSH, LH, E3G and PDG.")
                Text("Values the analyzer reported as out of range (for example PdG > 30.0) keep the limit in the value column and are listed in a **Flags** column, so nothing is lost.")
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

        case .working(let name):
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Reading \(name)…")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .failed(let message):
            VStack(spacing: 12) {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.leading)
                Button("Try another file") { model.reset() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

        case .loaded(let source, let result):
            VStack(alignment: .leading, spacing: 12) {
                Text(source.lastPathComponent).font(.headline).lineLimit(1)

                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                    GridRow { Text("Tests found").foregroundStyle(.secondary); Text("\(result.samples.count)") }
                    GridRow { Text("Readings").foregroundStyle(.secondary); Text("\(result.readingCount)") }
                    GridRow { Text("Date range").foregroundStyle(.secondary); Text(rangeText(result)) }
                    GridRow { Text("Report pages used").foregroundStyle(.secondary); Text("\(result.pagesWithData)") }
                }
                .font(.callout)

                if result.warnings.isEmpty {
                    Label("Every test has all four hormones.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.callout)
                } else {
                    DisclosureGroup("\(result.warnings.count) item\(result.warnings.count == 1 ? "" : "s") to check") {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 3) {
                                ForEach(result.warnings, id: \.self) { Text($0).font(.caption) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 90)
                    }
                    .font(.callout)
                }

                if let savedTo = model.savedTo {
                    HStack(spacing: 6) {
                        Label("Saved", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([savedTo])
                        }
                        .buttonStyle(.link)
                    }
                    .font(.callout)
                }

                Spacer(minLength: 0)

                HStack {
                    Button("Clear") { model.reset() }
                    Spacer()
                    Button("Save CSV…") { model.save() }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func rangeText(_ result: ParseResult) -> String {
        guard let first = result.samples.first, let last = result.samples.last else { return "—" }
        return first.dateText == last.dateText ? first.dateText : "\(first.dateText) – \(last.dateText)"
    }
}
