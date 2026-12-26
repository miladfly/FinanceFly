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
    @ObservedObject private var lock = AppLock.shared
    @State private var showQuick = false
    @State private var showMore = false

    private var showBar: Bool {
        model.loggedIn && model.loadedOnce && !model.modalOpen && !model.failed
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // Behind the (transparent) web view. Once the page is up: the page's green bar continues upwards
            // (pull to refresh shows green) and its ground downwards. Before that, and offline: all green.
            Group {
                if model.loadedOnce && !model.failed {
                    VStack(spacing: 0) {
                        model.dark ? Brand.bandNight : Brand.green
                        model.dark ? Brand.night : Brand.background
                    }
                } else {
                    model.dark ? Brand.bandNight : Brand.green
                }
            }
            .ignoresSafeArea()

            WebViewContainer(url: url, model: model)
                .ignoresSafeArea()
                .opacity(model.failed ? 0 : 1)

            if model.loading && !model.loadedOnce && !model.failed {
                VStack(spacing: 18) {
                    AppLogo().frame(width: 72, height: 72)
                    ProgressView().tint(.white)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if model.failed {
                OfflineView(
                    server: url.absoluteString,
                    message: model.errorText,
                    onRetry: { model.reload() },
                    onChangeServer: onChangeServer
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if showBar {
                AppTabBar(
                    selected: AppTab.from(path: model.path),
                    onSelect: { tab in
                        if let path = tab.path { model.navigate(path) } else { showMore = true }
                    },
                    onPlus: { showQuick = true }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: showBar)
        .preferredColorScheme(model.dark ? .dark : .light)
        .onAppear { model.onChangeServer = onChangeServer }
        .sheet(isPresented: $showQuick) {
            QuickSheet { action in
                showQuick = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { model.perform(action) }
            }
            .font(AppFont.font(.body))
            .presentationDetents([.height(420)])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(30)
            .preferredColorScheme(model.dark ? .dark : .light)
        }
        .sheet(isPresented: $showMore) {
            MoreSheet(model: model, lock: lock, onChangeServer: onChangeServer)
                .font(AppFont.font(.body))
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(30)
        }
        .alert("ورود با \(lock.biometryName)", isPresented: $model.showFaceOffer) {
            Button("فعال شود") { model.acceptFaceIDOffer() }
            Button("الان نه", role: .cancel) { model.declineFaceIDOffer() }
        } message: {
            Text("دفعه بعد بدون وارد کردن رمز و فقط با \(lock.biometryName) وارد شوید. اپ هم با \(lock.biometryName) قفل می‌شود.")
        }
    }
}

/// State shared between SwiftUI and the web page, plus the native side of the JS bridge.
@MainActor
final class BrowserModel: ObservableObject {
    @Published var loading = true
    @Published var loadedOnce = false
    @Published var failed = false
    @Published var errorText = ""
    @Published var dark = false
    @Published var loggedIn = false
    @Published var username = ""
    @Published var path = "/"
    @Published var modalOpen = false
    @Published var showFaceOffer = false

    weak var webView: WKWebView?
    var startURL: URL?
    var onChangeServer: (() -> Void)?
    private var offeredLogin: SavedLogin?
    /// After the user taps "logout", don't sign them straight back in.
    private var suppressAutoLogin = false
    private var pendingAutoLogin = false
    private let lock = AppLock.shared
    private var unlockObserver: NSObjectProtocol?

    init() {
        unlockObserver = NotificationCenter.default.addObserver(forName: AppLock.unlockedNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.afterUnlock() }
        }
    }

    deinit {
        if let unlockObserver { NotificationCenter.default.removeObserver(unlockObserver) }
    }

    var serverHost: String {
        guard let startURL else { return "" }
        var host = startURL.host ?? startURL.absoluteString
        if let port = startURL.port { host += ":\(port)" }
        return host
    }

    func reload() {
        failed = false
        loading = true
        if let webView, webView.url != nil {
            webView.reload()
        } else if let startURL {
            webView?.load(URLRequest(url: startURL))
        }
    }

    // MARK: Calls into the page

    private func js(_ code: String) {
        webView?.evaluateJavaScript(code, completionHandler: nil)
    }

    private func literal(_ value: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed),
              let text = String(data: data, encoding: .utf8) else { return "null" }
        return text
    }

    private func callApp(_ fn: String, _ arg: Any) {
        js("window.FinanceFlyApp && window.FinanceFlyApp.\(fn) && window.FinanceFlyApp.\(fn)(\(literal(arg)))")
    }

    func navigate(_ path: String) { callApp("navigate", path) }
    func setTheme(dark: Bool) { self.dark = dark; callApp("setTheme", dark ? "dark" : "light") }
    func logout() { callApp("logout", "") }

    func perform(_ action: QuickAction) {
        switch action {
        case .receive: callApp("quick", "in")
        case .pay: callApp("quick", "out")
        case .sale: navigate("/invoices/new?kind=sale")
        case .purchase: navigate("/invoices/new?kind=purchase")
        case .quote: navigate("/quotes/new")
        }
    }

    // MARK: Messages from the page

    func handle(_ body: [String: Any]) {
        guard let action = body["action"] as? String else { return }
        switch action {
        case "changeServer":
            onChangeServer?()
        case "theme":
            dark = (body["value"] as? String) == "dark"
        case "route":
            path = body["path"] as? String ?? "/"
        case "modal":
            modalOpen = body["open"] as? Bool ?? false
        case "auth":
            loggedIn = body["loggedIn"] as? Bool ?? false
            username = body["username"] as? String ?? ""
        case "loginPage":
            loggedIn = false
            modalOpen = false
            onLoginPage()
        case "loggedIn":
            if let u = body["username"] as? String, let p = body["password"] as? String {
                onLoggedIn(SavedLogin(username: u, password: p))
            }
        case "loggedOut":
            suppressAutoLogin = true
        case "faceLogin":
            Task { await faceLogin() }
        case "faceLoginFailed":
            LoginStore.delete(server: serverHost)
        default:
            break
        }
    }

    // MARK: Face ID login

    private func onLoginPage() {
        guard LoginStore.load(server: serverHost) != nil else { return }
        callApp("showFaceLogin", lock.biometryName)
        if suppressAutoLogin { return }
        if lock.locked {
            pendingAutoLogin = true
        } else {
            Task { await faceLogin() }
        }
    }

    private func afterUnlock() {
        guard pendingAutoLogin else { return }
        pendingAutoLogin = false
        Task { await faceLogin() }
    }

    private func faceLogin() async {
        guard let saved = LoginStore.load(server: serverHost) else { return }
        if !lock.justUnlocked {
            guard await lock.authenticate(reason: "ورود به FinanceFly") else { return }
        }
        callApp("login", ["username": saved.username, "password": saved.password])
    }

    private func onLoggedIn(_ login: SavedLogin) {
        suppressAutoLogin = false
        if lock.enabled {
            LoginStore.save(login, server: serverHost)
            return
        }
        let askedKey = "faceIDAsked-\(serverHost)"
        guard lock.biometryAvailable, !UserDefaults.standard.bool(forKey: askedKey) else { return }
        UserDefaults.standard.set(true, forKey: askedKey)
        offeredLogin = login
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.showFaceOffer = true }
    }

    func acceptFaceIDOffer() {
        guard let login = offeredLogin else { return }
        offeredLogin = nil
        Task {
            if await lock.authenticate(reason: "فعال‌سازی ورود با \(lock.biometryName)") {
                LoginStore.save(login, server: serverHost)
                lock.enabled = true
                Haptics.success()
            }
        }
    }

    func declineFaceIDOffer() {
        offeredLogin = nil
    }
}

private struct OfflineView: View {
    let server: String
    let message: String
    let onRetry: () -> Void
    let onChangeServer: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            // drawn on the green band (see BrowserView's background)
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 48, weight: .semibold))
                .foregroundStyle(Brand.lime)
            Text("اتصال به سرور برقرار نشد")
                .font(AppFont.font(.title2, weight: .bold))
                .foregroundStyle(.white)
            Text(message)
                .font(AppFont.font(.callout))
                .foregroundStyle(.white.opacity(0.78))
                .multilineTextAlignment(.center)
            Text(server)
                .font(.footnote.monospaced())
                .foregroundStyle(.white.opacity(0.6))
            Button(action: onRetry) {
                Text("تلاش دوباره").bold()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(Brand.green)
                    .background(Brand.lime)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            Button("تغییر آدرس سرور", action: onChangeServer)
                .foregroundStyle(.white)
                .padding(.top, 4)
        }
        .padding(28)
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

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model, serverURL: url)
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
        // over-scrolling shows the native background (green above the page), not the page's own colour
        webView.underPageBackgroundColor = .clear
        // Let the page handle the notch / home indicator itself (viewport-fit=cover + env(safe-area-inset-*)).
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.customUserAgent = nil

        let refresh = UIRefreshControl()
        refresh.tintColor = .white // it spins over the green band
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
        weak var webView: WKWebView?
        private var downloadFiles: [ObjectIdentifier: URL] = [:]

        init(model: BrowserModel, serverURL: URL) {
            self.model = model
            self.serverURL = serverURL
        }

        @objc func pullToRefresh(_ sender: UIRefreshControl) {
            webView?.reload()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { sender.endRefreshing() }
        }

        // MARK: Bridge messages

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let action = body["action"] as? String else { return }
            if action == "print" {
                printPage(title: body["title"] as? String ?? "FinanceFly")
            } else if action == "printHTML", let html = body["html"] as? String {
                printHTML(html, title: body["title"] as? String ?? "FinanceFly")
            } else {
                model.handle(body)
            }
        }

        // MARK: Invoice printing: one A4 page, built off-screen as a PDF

        /// A4 at 96 CSS px per inch (210 x 297 mm).
        private let a4 = CGSize(width: 794, height: 1123)
        private var printWebView: WKWebView?
        private var printTitle = "FinanceFly"

        /// The print page shrinks itself to one A4 page when it can (window.__fitInvoice, see client/src/print.js).
        private let fitScript = "return window.__fitInvoice ? await window.__fitInvoice() : true;"

        private func printHTML(_ html: String, title: String) {
            guard printWebView == nil else { return }
            printTitle = title
            let pv = WKWebView(frame: CGRect(origin: CGPoint(x: -10000, y: 0), size: a4))
            pv.navigationDelegate = self
            pv.isOpaque = true
            pv.backgroundColor = .white
            // It must be in a window to render; it sits far off-screen.
            webView?.window?.addSubview(pv)
            printWebView = pv
            pv.loadHTMLString(html, baseURL: serverURL)
        }

        private func finishPrint(_ pv: WKWebView) async {
            let fits = ((try? await pv.callAsyncJavaScript(fitScript, contentWorld: .page)) as? Bool) ?? true
            if fits {
                // One page: an exact A4 PDF the user can print or share with the customer.
                let config = WKPDFConfiguration()
                config.rect = CGRect(origin: .zero, size: a4)
                pv.createPDF(configuration: config) { [weak self] result in
                    guard let self else { return }
                    switch result {
                    case .success(let data):
                        self.cleanupPrint()
                        self.presentPrint(item: data, formatter: nil)
                    case .failure:
                        self.presentPrint(item: nil, formatter: pv.viewPrintFormatter())
                    }
                }
            } else {
                // Long invoice: let iOS split it over A4 pages using the page's print styles.
                presentPrint(item: nil, formatter: pv.viewPrintFormatter())
            }
        }

        private func presentPrint(item: Data?, formatter: UIPrintFormatter?) {
            let info = UIPrintInfo(dictionary: nil)
            info.outputType = .general
            info.jobName = printTitle
            let printer = UIPrintInteractionController.shared
            printer.printInfo = info
            printer.printingItem = item
            printer.printFormatter = formatter
            printer.present(animated: true) { [weak self] _, _, _ in
                self?.cleanupPrint()
            }
        }

        private func cleanupPrint() {
            printWebView?.removeFromSuperview()
            printWebView = nil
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
            if webView === printWebView { return }
            Task { @MainActor in self.model.loading = true }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if webView === printWebView {
                Task { await finishPrint(webView) }
                return
            }
            Task { @MainActor in
                self.model.loading = false
                self.model.loadedOnce = true
                self.model.failed = false
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if webView === printWebView { printFailed(); return }
            fail(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if webView === printWebView { printFailed(); return }
            fail(error)
        }

        private func printFailed() {
            cleanupPrint()
            printPage(title: printTitle)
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
