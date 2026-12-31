import PhotosUI
import SwiftUI
import UIKit

struct SettingsScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var form = Settings()
    @State private var ready = false
    @State private var photo: PhotosPickerItem?
    @State private var busy = false
    @State private var error: String?
    @State private var current = ""
    @State private var next = ""
    @State private var again = ""
    @State private var confirmLogoutAll = false
    @State private var export: ExportFile?
    @State private var choosingBackup = false
    @State private var restoreData: Data?
    @State private var confirmRestore = false

    var body: some View {
        Screen(refresh: { await reload() }) {
            business
            password
            backup
        }
        .pageTitle("تنظیمات")
        .task { await reload() }
        .onChange(of: photo) { _, item in Task { await load(item) } }
        .sheet(item: $export) { ShareSheet(url: $0.url) }
        .fileImporter(isPresented: $choosingBackup, allowedContentTypes: [.json]) { result in pickBackup(result) }
        .confirmationDialog("همه اطلاعات فعلی با محتوای فایل پشتیبان جایگزین شود؟", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("بازیابی", role: .destructive) { Task { await restore() } }
            Button("انصراف", role: .cancel) { restoreData = nil }
        }
    }

    private func reload() async {
        await model.refreshBasics()
        if !ready { form = model.settings; ready = true }
    }

    private var currencyPicker: some View {
        let current = form.currency?.isEmpty == false ? form.currency! : "تومان"
        var units = ["تومان", "ریال", "دلار"]
        if !units.contains(current) { units.append(current) }
        return VStack(alignment: .leading, spacing: 6) {
            Text("واحد پول").ff(.subheadline, .semibold).foregroundStyle(Theme.muted)
            Segmented(options: units.map { ($0, $0) }, selection: Binding(get: { current }, set: { form.currency = $0 }))
            Text("فقط نام واحد عوض می‌شود؛ مبلغ‌های ثبت‌شده تبدیل نمی‌شوند.").ff(.caption).foregroundStyle(Theme.muted)
        }
    }

    // MARK: business

    private var business: some View {
        Card(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("اطلاعات کسب‌وکار").ff(.headline, .bold).foregroundStyle(Theme.ink)
                Text("در سربرگ فاکتورها نمایش داده می‌شود").ff(.caption).foregroundStyle(Theme.muted)
            }
            logoPicker
            TextBox(label: "نام کسب‌وکار", text: field(\.businessName))
            TextBox(label: "شعار / زمینه کاری", text: field(\.tagline), placeholder: "خدمات شبکه، سرور و تجهیزات IT")
            TextBox(label: "ایمیل", text: field(\.email), keyboard: .emailAddress)
            TextBox(label: "وب‌سایت", text: field(\.website), keyboard: .URL)
            currencyPicker
            TextBox(label: "تلفن", text: field(\.phone), keyboard: .phonePad)
            TextBox(label: "کد اقتصادی / شناسه ملی", text: field(\.economicCode), keyboard: .numbersAndPunctuation)
            TextBox(label: "آدرس", text: field(\.address), lines: 2)
            TextBox(label: "اطلاعات پرداخت (روی فاکتور)", text: field(\.bankInfo), placeholder: "شماره کارت: ...\nشبا: IR...", lines: 3)
            TextBox(label: "متن پایین فاکتور", text: field(\.invoiceFooter), lines: 2)
            if let error { ErrorBanner(error) }
            Button { Task { await save() } } label: {
                if busy { ProgressView().tint(Theme.onFill) } else { Text("ذخیره") }
            }
            .buttonStyle(FilledButtonStyle())
            .disabled(busy)
        }
    }

    private func field(_ key: WritableKeyPath<Settings, String?>) -> Binding<String> {
        Binding(get: { form[keyPath: key] ?? "" }, set: { form[keyPath: key] = $0 })
    }

    private var logoImage: UIImage? { Self.image(from: form.logo) }

    private var logoPicker: some View {
        HStack(spacing: 12) {
            Group {
                if let logoImage {
                    Image(uiImage: logoImage).resizable().scaledToFit()
                } else {
                    Text("بدون لوگو").ff(.caption2).foregroundStyle(Theme.muted)
                }
            }
            .frame(width: 70, height: 70)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.border))
            VStack(alignment: .leading, spacing: 8) {
                PhotosPicker(selection: $photo, matching: .images) {
                    Label("انتخاب لوگو", systemImage: "photo")
                        .ff(.subheadline, .semibold)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                if !(form.logo ?? "").isEmpty {
                    Button("حذف لوگو") { form.logo = "" }.ff(.footnote).foregroundStyle(Theme.red)
                }
            }
        }
    }

    private static func image(from dataURL: String?) -> UIImage? {
        guard let dataURL, let comma = dataURL.firstIndex(of: ","),
              let data = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...])) else { return nil }
        return UIImage(data: data)
    }

    /// Keep the logo small (at most 320 points on its long side), as the web app does.
    private func load(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data),
              image.size.width > 0, image.size.height > 0 else {
            model.notify("فایل تصویر قابل خواندن نیست", error: true)
            return
        }
        let k = min(1, 320 / max(image.size.width, image.size.height))
        let size = CGSize(width: (image.size.width * k).rounded(), height: (image.size.height * k).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let png = UIGraphicsImageRenderer(size: size, format: format).pngData { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        form.logo = "data:image/png;base64," + png.base64EncodedString()
    }

    private func save() async {
        hideKeyboard()
        error = nil
        busy = true
        defer { busy = false }
        let body: [String: Any?] = [
            "business_name": form.businessName ?? "", "currency": form.currency ?? "", "phone": form.phone ?? "",
            "address": form.address ?? "", "invoice_footer": form.invoiceFooter ?? "", "economic_code": form.economicCode ?? "",
            "logo": form.logo ?? "", "bank_info": form.bankInfo ?? "", "tagline": form.tagline ?? "",
            "email": form.email ?? "", "website": form.website ?? "",
        ]
        do {
            try await model.send("PUT", "/settings", body)
            await model.refreshBasics()
            model.changed("تنظیمات ذخیره شد")
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: password

    private var password: some View {
        Card(spacing: 12) {
            Text("تغییر رمز عبور").ff(.headline, .bold).foregroundStyle(Theme.ink)
            TextBox(label: "رمز فعلی", text: $current, secure: true)
            TextBox(label: "رمز جدید (حداقل ۸ کاراکتر)", text: $next, secure: true)
            TextBox(label: "تکرار رمز جدید", text: $again, secure: true)
            Button("تغییر رمز") { Task { await changePassword() } }.buttonStyle(FilledButtonStyle())
            Button("خروج از همه دستگاه‌ها") { confirmLogoutAll = true }
                .buttonStyle(SoftButtonStyle(color: Theme.red, full: true))
                .confirmationDialog("خروج از همه دستگاه‌ها؟", isPresented: $confirmLogoutAll, titleVisibility: .visible) {
                    Button("خروج از همه", role: .destructive) { Task { await model.signOut(everywhere: true) } }
                    Button("انصراف", role: .cancel) {}
                } message: {
                    Text("همه مرورگرها و گوشی‌های واردشده، از جمله همین دستگاه، خارج می‌شوند.")
                }
            Text("با تغییر رمز، همه دستگاه‌های دیگر خودکار از حساب خارج می‌شوند.").ff(.caption).foregroundStyle(Theme.muted)
        }
    }

    private func changePassword() async {
        hideKeyboard()
        guard next.count >= 8 else { model.notify("رمز جدید باید حداقل ۸ کاراکتر باشد", error: true); return }
        guard next == again else { model.notify("تکرار رمز جدید یکسان نیست", error: true); return }
        do {
            try await model.changePassword(current: current, next: next)
            current = ""
            next = ""
            again = ""
            model.notify("رمز عبور تغییر کرد؛ بقیه دستگاه‌ها از حساب خارج شدند")
        } catch {
            model.notify(error.localizedDescription, error: true)
        }
    }

    // MARK: backup

    private var backup: some View {
        Card(spacing: 10) {
            Text("پشتیبان‌گیری").ff(.headline, .bold).foregroundStyle(Theme.ink)
            Text("به‌طور منظم از اطلاعات خود نسخه پشتیبان بگیرید.").ff(.caption).foregroundStyle(Theme.muted)
            Button { Task { await downloadBackup() } } label: { Label("دریافت فایل پشتیبان", systemImage: "square.and.arrow.down") }
                .buttonStyle(FilledButtonStyle())
            Button { choosingBackup = true } label: { Label("بازیابی از فایل", systemImage: "arrow.counterclockwise") }
                .buttonStyle(SoftButtonStyle(full: true))
        }
    }

    private func downloadBackup() async {
        do {
            let data = try await model.raw("GET", "/backup")
            export = ExportFile.write(data, name: "financefly-backup-\(Jalali.todayIso).json")
        } catch {
            model.notify(error.localizedDescription, error: true)
        }
    }

    private func pickBackup(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), (try? JSONSerialization.jsonObject(with: data)) is [String: Any] else {
            model.notify("فایل پشتیبان نامعتبر است", error: true)
            return
        }
        restoreData = data
        confirmRestore = true
    }

    private func restore() async {
        guard let data = restoreData else { return }
        restoreData = nil
        do {
            _ = try await model.raw("POST", "/restore", body: data)
            ready = false
            await reload()
            model.changed("بازیابی انجام شد")
        } catch {
            model.notify(error.localizedDescription, error: true)
        }
    }
}
