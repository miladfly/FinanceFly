import SwiftUI
import UIKit
import WebKit

/// Shows the FinanceFly web app from the user's server inside a native WKWebView.
/// Adds native printing (invoice -> AirPrint / PDF), file downloads (backup, Excel) via the
/// share sheet, pull-to-refresh, and an offline screen.
struct BrowserView: View {
    let url: URL
    let onChangeServer: () -> Void

    @StateObject private var model = BrowserModel()

    var body: some View {
        ZStack {
            (model.dark ? Color(red: 0.06, green: 0.07, blue: 0.12) : Brand.background)
                .ignoresSafeArea()

            WebViewContainer(url: url, model: model, onChangeServer: onChangeServer)
                .ignoresSafeArea()
                .opacity(model.failed ? 0 : 1)

            if model.loading && !model.loadedOnce && !model.failed {
                VStack(spacing: 18) {
                    AppLogo().frame(width: 72, height: 72)
                    ProgressView()
                }
            }

            if model.failed {
                OfflineView(
                    server: url.absoluteString,
                    message: model.errorText,
                    onRetry: { model.reload() },
                    onChangeServer: onChangeServer
                )
            }
        }
        .preferredColorScheme(model.dark ? .dark : .light)
    }
}

@MainActor
final class BrowserModel: ObservableObject {
    @Published var loading = true
    @Published var loadedOnce = false
    @Published var failed = false
    @Published var errorText = ""
    @Published var dark = false
    weak var webView: WKWebView?
    var startURL: URL?

    func reload() {
        failed = false
        loading = true
        if let webView, webView.url != nil {
            webView.reload()
        } else if let startURL {
            webView?.load(URLRequest(url: startURL))
        }
    }
}

private struct OfflineView: View {
    let server: String
    let message: String
    let onRetry: () -> Void
    let onChangeServer: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 48, weight: .semibold))
                .foregroundStyle(Brand.indigo)
            Text("اتصال به سرور برقرار نشد")
                .font(.title2.bold())
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text(server)
                .font(.footnote.monospaced())
                .foregroundStyle(.secondary)
                .environment(\.layoutDirection, .leftToRight)
            Button(action: onRetry) {
                Text("تلاش دوباره").bold()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(.white)
                    .background(Brand.gradient)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            Button("تغییر آدرس سرور", action: onChangeServer)
                .padding(.top, 4)
        }
        .padding(28)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

/// JavaScript bridge injected into every page. The web app looks for window.FinanceFlyNative.
private let bridgeScript = """
(function () {
  var post = function (msg) { try { window.webkit.messageHandlers.ff.postMessage(msg); } catch (e) {} };
  window.FinanceFlyNative = {
    platform: 'ios',
    changeServer: function () { post({ action: 'changeServer' }); }
  };
  window.print = function () { post({ action: 'print', title: document.title || 'FinanceFly' }); };
  var sendTheme = function () {
    post({ action: 'theme', value: document.documentElement.getAttribute('data-theme') || 'light' });
  };
  document.addEventListener('DOMContentLoaded', function () {
    sendTheme();
    new MutationObserver(sendTheme).observe(document.documentElement, { attributes: true, attributeFilter: ['data-theme'] });
  });
})();
"""

private struct WebViewContainer: UIViewRepresentable {
    let url: URL
    let model: BrowserModel
    let onChangeServer: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model, serverURL: url, onChangeServer: onChangeServer)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(source: bridgeScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.add(WeakScriptHandler(context.coordinator), name: "ff")
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        // Let the page handle the notch / home indicator itself (viewport-fit=cover + env(safe-area-inset-*)).
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.customUserAgent = nil

        let refresh = UIRefreshControl()
        refresh.addTarget(context.coordinator, action: #selector(Coordinator.pullToRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        context.coordinator.webView = webView
        model.webView = webView
        model.startURL = url
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "ff")
    }

    /// Avoids a retain cycle between WKUserContentController and the coordinator.
    @MainActor
    final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
        weak var target: WKScriptMessageHandler?
        init(_ target: WKScriptMessageHandler) { self.target = target }
        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            target?.userContentController(c, didReceive: message)
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate {
        let model: BrowserModel
        let serverURL: URL
        let onChangeServer: () -> Void
        weak var webView: WKWebView?
        private var downloadFiles: [ObjectIdentifier: URL] = [:]

        init(model: BrowserModel, serverURL: URL, onChangeServer: @escaping () -> Void) {
            self.model = model
            self.serverURL = serverURL
            self.onChangeServer = onChangeServer
        }

        @objc func pullToRefresh(_ sender: UIRefreshControl) {
            webView?.reload()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { sender.endRefreshing() }
        }

        // MARK: Bridge messages

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let action = body["action"] as? String else { return }
            switch action {
            case "changeServer":
                Task { @MainActor in self.onChangeServer() }
            case "print":
                printPage(title: body["title"] as? String ?? "FinanceFly")
            case "theme":
                let dark = (body["value"] as? String) == "dark"
                Task { @MainActor in self.model.dark = dark }
            default:
                break
            }
        }

        private func printPage(title: String) {
            guard let webView else { return }
            let info = UIPrintInfo(dictionary: nil)
            info.outputType = .general
            info.jobName = title
            let printer = UIPrintInteractionController.shared
            printer.printInfo = info
            printer.printFormatter = webView.viewPrintFormatter()
            printer.present(animated: true)
        }

        // MARK: Navigation

        private func isOwnServer(_ url: URL?) -> Bool {
            guard let url else { return false }
            if url.scheme == "blob" || url.scheme == "data" || url.scheme == "about" { return true }
            return url.host == serverURL.host && url.port == serverURL.port
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            if navigationAction.shouldPerformDownload {
                decisionHandler(.download)
                return
            }
            if let url = navigationAction.request.url, !isOwnServer(url),
               navigationAction.targetFrame?.isMainFrame ?? true,
               ["http", "https", "tel", "mailto"].contains(url.scheme ?? "") {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
            let disposition = (navigationResponse.response as? HTTPURLResponse)?
                .value(forHTTPHeaderField: "Content-Disposition") ?? ""
            if disposition.lowercased().hasPrefix("attachment") || !navigationResponse.canShowMIMEType {
                decisionHandler(.download)
            } else {
                decisionHandler(.allow)
            }
        }

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            download.delegate = self
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            download.delegate = self
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            Task { @MainActor in self.model.loading = true }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { @MainActor in
                self.model.loading = false
                self.model.loadedOnce = true
                self.model.failed = false
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            fail(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            fail(error)
        }

        private func fail(_ error: Error) {
            let ns = error as NSError
            // Cancelled loads (e.g. a quick second tap) and handed-off downloads are not real failures.
            if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
            if ns.domain == "WebKitErrorDomain" && ns.code == 102 { return }
            Task { @MainActor in
                self.model.loading = false
                self.model.failed = true
                self.model.errorText = "اینترنت، آدرس سرور و روشن بودن سرور را بررسی کنید."
            }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            webView.reload()
        }

        // MARK: Popups and JS dialogs

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            // target="_blank": open our own pages in place, everything else in Safari.
            if let url = navigationAction.request.url {
                if isOwnServer(url) { webView.load(navigationAction.request) } else { UIApplication.shared.open(url) }
            }
            return nil
        }

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable () -> Void) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "باشه", style: .default) { _ in completionHandler() })
            if !present(alert) { completionHandler() }
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable (Bool) -> Void) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "انصراف", style: .cancel) { _ in completionHandler(false) })
            alert.addAction(UIAlertAction(title: "تایید", style: .default) { _ in completionHandler(true) })
            if !present(alert) { completionHandler(false) }
        }

        // MARK: Downloads -> share sheet

        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                      suggestedFilename: String, completionHandler: @escaping @MainActor @Sendable (URL?) -> Void) {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let name = suggestedFilename.isEmpty ? "FinanceFly" : suggestedFilename
            let file = dir.appendingPathComponent(name)
            downloadFiles[ObjectIdentifier(download)] = file
            completionHandler(file)
        }

        func downloadDidFinish(_ download: WKDownload) {
            guard let file = downloadFiles.removeValue(forKey: ObjectIdentifier(download)) else { return }
            let share = UIActivityViewController(activityItems: [file], applicationActivities: nil)
            if let pop = share.popoverPresentationController, let view = webView {
                pop.sourceView = view
                pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
                pop.permittedArrowDirections = []
            }
            present(share)
        }

        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            downloadFiles.removeValue(forKey: ObjectIdentifier(download))
            let alert = UIAlertController(title: nil, message: "دریافت فایل ناموفق بود.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "باشه", style: .default))
            present(alert)
        }

        @discardableResult
        private func present(_ vc: UIViewController) -> Bool {
            guard var top = webView?.window?.rootViewController else { return false }
            while let next = top.presentedViewController { top = next }
            top.present(vc, animated: true)
            return true
        }
    }
}
