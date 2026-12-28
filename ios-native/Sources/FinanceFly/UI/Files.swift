import PDFKit
import SwiftUI
import UIKit

/// A temporary file to show or share.
struct ExportFile: Identifiable {
    let url: URL
    var id: String { url.path }

    static func write(_ data: Data, name: String) -> ExportFile? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = folder.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return ExportFile(url: url)
        } catch {
            return nil
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct PDFViewer: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.backgroundColor = .secondarySystemBackground
        view.document = PDFDocument(url: url)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
}

/// Shows the PDF of an invoice before printing or sending it.
struct PDFPreview: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    @State private var share: ExportFile?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("بستن") { dismiss() }
                Spacer()
                Text("پیش‌نمایش چاپ").ff(.headline, .bold).foregroundStyle(Theme.ink)
                Spacer()
                Button {
                    share = ExportFile(url: url)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("ارسال")
            }
            .padding(14)
            PDFViewer(url: url)
            HStack(spacing: 10) {
                Button { printFile() } label: { Label("چاپ", systemImage: "printer") }
                    .buttonStyle(FilledButtonStyle())
                Button { share = ExportFile(url: url) } label: { Label("ارسال فایل", systemImage: "paperplane") }
                    .buttonStyle(SoftButtonStyle(full: true))
            }
            .padding(14)
        }
        .background(Theme.bg)
        .sheet(item: $share) { ShareSheet(url: $0.url) }
    }

    private func printFile() {
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = url.deletingPathExtension().lastPathComponent
        controller.printInfo = info
        controller.printingItem = url
        controller.present(animated: true)
    }
}
