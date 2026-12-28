# FinanceFly برای اندروید

اپ اندروید همان سایت روی سرور خودتان است، با منوی پایین، دکمه **+**، قفل و ورود با اثر انگشت، چاپ فاکتور و ذخیره فایل‌ها به‌صورت بومی. اطلاعات فقط روی سرور است.

- اندروید ۸ به بالا
- جاوا، بدون Gradle و بدون Android Studio

## ساخت APK

روی Ubuntu یا Debian:

```bash
sudo apt install openjdk-17-jdk aapt zipalign apksigner android-sdk-platform-23 zip curl
```

```bash
cd android-native && ./build.sh
```

خروجی: `build/FinanceFly.apk`. بار اول دو ابزار (D8 گوگل و کلاس‌های اندروید ۱۴ از Maven Central) دانلود و با checksum بررسی می‌شوند.

اختیاری:

- `DEFAULT_SERVER=https://finance.example.com ./build.sh` — آدرس سرور از قبل پر می‌شود.
- فونت IRANSans (FaNum) را در `fonts/` بگذارید (`fonts/README.md`).

## کلید امضا — مهم

بار اول `financefly.jks` و `financefly.pass` ساخته می‌شوند. **هر دو را جای امن نگه دارید** و در گیت نگذارید (git نادیده‌شان می‌گیرد). اندروید فقط وقتی نسخه جدید را روی قبلی نصب می‌کند که با همان کلید امضا شده باشد. اگر کلید گم شود، باید اپ را حذف و دوباره نصب کنید (اطلاعات روی سرور است و پاک نمی‌شود).

برای هر نسخه جدید، `versionCode` را در `AndroidManifest.xml` یکی زیاد کنید.

## نصب روی گوشی

فایل APK را به گوشی بفرستید (مثلاً در Saved Messages تلگرام)، رویش بزنید و اجازه «نصب برنامه‌های ناشناس» را برای همان برنامه بدهید. یا با کابل:

```bash
adb install -r build/FinanceFly.apk
```

## اتصال به سرور

بار اول آدرس سایت را می‌پرسد. برای آدرس اینترنتی فقط `https` پذیرفته می‌شود؛ `http` فقط برای شبکه خانه (مثل `http://192.168.1.10:3000`).
