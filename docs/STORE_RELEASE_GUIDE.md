# Nokto (Connect Games) — App Store & Google Play Yayınlama Rehberi

Bu rehber, **Mac bilgisayar olmadan** Windows üzerinden **Nokto** (`com.connectgames.dots`, v1.1.0) oyununu hem **Apple App Store (iOS / TestFlight)** hem de **Google Play (Android)** mağazalarına yayınlamanız için adım adım hazırlanmıştır. Hazır App Store Connect kopyala-yapıştır metinleri için ayrıca [`docs/APP_STORE_SUBMISSION_CHECKLIST.md`](./APP_STORE_SUBMISSION_CHECKLIST.md) dosyasına bakın.

---

## Hazır Olan Teknik Altyapı
- **Bundle ID / Application ID:** `com.connectgames.dots` (Android & iOS uyumlu)
- **Android Hedef SDK & Araç Zinciri:** `compileSdk = 36`, `targetSdk = 36` (Google Play 2026 API 36 zorunluluğuna uyumlu), Java 17, AGP `8.9.1`, Kotlin `2.1.10`, Gradle `8.11.1`
- **Apple Gizlilik Manifestosu:** `ios/Runner/PrivacyInfo.xcprivacy` (`NSPrivacyAccessedAPICategoryUserDefaults` / `CA92.1` Xcode projesine kayıtlı)
- **İhracat Şifreleme Beyanı:** `ios/Runner/Info.plist` içinde `ITSAppUsesNonExemptEncryption = false` tanımlı
- **Çevrimdışı Paketli Fontlar & Sıfır İnternet İzni:** `assets/fonts/` içinde OFL lisanslı **Fredoka** ve **Nunito** statik `.ttf` dosyaları; Android release manifestinde gereksiz `INTERNET` izni yok
- **Bulut CI/CD:** `codemagic.yaml` içinde `ios-release` (Mac mini M2 → TestFlight/App Store, Flutter `stable`, Xcode `26`) ve `android-release` (`.aab` & `.apk` → Google Play) hazır
- **Gizlilik Politikası ve Destek Sayfası:** `docs/index.html` (Destek URL) ve `docs/PRIVACY_POLICY.html` (Türkçe + İngilizce, GitHub Pages'e doğrudan yüklenmeye hazır) + uygulama içi `Nasıl Oynanır → Gizlilik Politikası` ekranı

---

## Adım 1 — Apple Developer Program Üyeliği (Mac Gerektirmez!)
1. iPhone'unuzda App Store'dan resmi **Apple Developer** uygulamasını indirin.
2. Apple Kimliğinizle giriş yapıp **Enroll Now** (Şimdi Kayıt Ol) adımlarını tamamlayın (yıllık 99 USD).
3. Hesap onaylandıktan sonra (genellikle 24–48 saat) [App Store Connect](https://appstoreconnect.apple.com) paneline giriş yapın:
   - **Certificates, Identifiers & Profiles → Identifiers** bölümünden `com.connectgames.dots` Bundle ID'sini oluşturun.
   - **Apps → + → New App** ile **Nokto** (iOS, Primary Language: Turkish, Bundle ID: `com.connectgames.dots`, SKU: `connectgames-dots-001`) kaydını açın.
   - Oluşturulan uygulamanın **App Information → Apple ID** değeri (`6853873834`) `codemagic.yaml` içindeki `APP_STORE_APPLE_ID` alanında tanımlıdır.
   - **TestFlight → Internal Testing** bölümünden **`Internal Testers`** adında otomatik dağıtım açık bir iç test grubu oluşturup kendi Apple Kimliğinizi ekleyin (App Store Connect, Codemagic üzerinden yüklenen her yeni derlemeyi External Beta Review beklemeden bu iç gruba otomatik olarak sunar).
4. **App Store Connect API Key** oluşturun:
   - **Users and Access → Integrations → App Store Connect API → Generate API Key** (Role: **App Manager**).
   - **Issuer ID**, **Key ID** ve indirilen `.p8` dosyasını güvenli bir yerde saklayın (`.p8` dosyaları `.gitignore` içindedir, asla GitHub'a göndermeyin).

---

## Adım 2 — Google Play Console Hesabı ve Android İmza Anahtarı
1. [Google Play Console](https://play.google.com/console) üzerinden geliştirici hesabı oluşturun (tek seferlik 25 USD).
2. Yeni uygulama oluşturun: Ad **Nokto**, Varsayılan dil **Türkçe**, Tür **Oyun**, Ücretsiz.
3. Windows PowerShell'de tek seferlik Android yükleme anahtarını (keystore) üretin (JDK 17 kurulu değilse Adoptium Temurin 17 kurun):
   ```powershell
   keytool -genkey -v -keystore android/upload-keystore.jks `
     -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
4. `android/key.properties.example` dosyasını `android/key.properties` olarak kopyalayıp kendi şifrelerinizi yazın.
   - **Önemli:** Release derlemeleri `android/key.properties` ve geçerli `.jks` dosyası olmadan bilerek hata verir (yanlışlıkla debug-imzalı `.aab` üretilmesini önler). Yerel imzasız test için yalnızca `-PallowDebugReleaseSigning=true` bayrağı kullanılabilir.
   - `android/key.properties` ve `*.jks` dosyaları `.gitignore` içindedir; `upload-keystore.jks` dosyasının yedek kopyasını güvenli bir bulut/USB kasasında saklayın!
5. **Önemli — İlk `.aab` Yüklemesi Manuel Yapılmalıdır:**
   - Google Play Developer API, bir uygulama için **ilk `.aab` paketi Google Play Console web arayüzünden (Internal Testing) manuel olarak yüklenmeden** otomatik CI yüklemelerini kabul etmez.
   - İlk imzalı `.aab` dosyasını ister yerelden (`flutter build appbundle --release`), ister Codemagic `android-release` çıktılarından (Artifacts) indirerek Play Console → **Testing → Internal testing** ekranına bir kez manuel yükleyin.
6. **Google Play Service Account Yetkisi:**
   - Google Cloud Console'da Service Account JSON anahtarını oluşturduktan sonra Google Play Console → **Users and permissions → Invite new users** bölümünden bu service account e-postasını ekleyin ve **Nokto** uygulaması için **Releases (Internal / Testing / Production)** izinlerini açıkça tanımlayın.

---

## Adım 3 — Destek ve Gizlilik Sayfalarını GitHub Pages ile Ücretsiz Yayınlayın
Apple ve Google mağaza formları herkese açık HTTPS Destek ve Gizlilik Politikası URL'leri ister:
1. `docs/index.html` ve `docs/PRIVACY_POLICY.html` dosyalarındaki geliştirici iletişim adresi (`coskunerberke3@gmail.com`) günceldir.
2. Projeyi GitHub'a gönderin:
   ```powershell
   git push -u origin main
   ```
3. GitHub repo ayarlarından **Settings → Pages → Source: Deploy from a branch (`main` / `/docs`)** seçeneğini etkinleştirin.
4. ~1 dakika sonra sayfalarınız şu adreslerde yayında olur:
   - **Support URL:** `https://coskunerberke.github.io/Dots/`
   - **Privacy Policy URL:** `https://coskunerberke.github.io/Dots/PRIVACY_POLICY.html`
5. Bu URL'leri hem App Store Connect hem Google Play Console alanlarına yapıştırın.

---

## Adım 4 — Codemagic ile Mac'siz iOS & Android Derleme
1. [Codemagic.io](https://codemagic.io) hesabınızı GitHub ile bağlayın (ücretsiz planda aylık 500 **Mac mini M2** dakikası bulunur) ve `dots` deposunu seçin.
2. **iOS Kurulumu (`ios-release`):**
   - **Teams → Integrations → App Store Connect** bölümüne `codemagic_app_store_connect` adıyla API Key (`.p8`, Key ID, Issuer ID) bilgilerinizi ekleyin.
   - **Teams → Code signing identities** bölümünde iOS **Automatic code signing** için App Store Connect bağlantısını doğrulayın (veya kendi Apple Distribution sertifikanızı + `com.connectgames.dots` App Store Provisioning Profile dosyanızı ekleyin — yalnızca API anahtarı eklemek yetmez, imzalama kimliğinin aktif olması gerekir).
   - `codemagic.yaml` içinde `xcode: 26` sabitlenmiştir (Apple iOS 26 SDK asgari şartını karşılar; ileride Xcode 27+ sürümüne geçerken Apple'ın `UIScene` yaşam döngüsü göçünü kontrol edin).
3. **Android Kurulumu (`android-release`):**
   - **Teams → Code signing identities → Android keystores** bölümüne `upload-keystore.jks` dosyanızı `connectgames_dots_keystore` referans adıyla yükleyin.
   - **Environment variables** altında `google_play_credentials` grubunu oluşturup Play Console Service Account JSON içeriğini `GCLOUD_SERVICE_ACCOUNT_CREDENTIALS` değişkenine ekleyin.
   - **Ücretsiz Plan Notu:** `codemagic.yaml` içindeki `linux_x2` makinesi ücretli Codemagic planlarında açılır; ücretsiz planda aylık 500 Mac mini M2 dakikanızdan yararlanmak için `android-release` altındaki `instance_type` değerini `mac_mini_m2` yapabilirsiniz.
4. Codemagic'te **`ios-release`** ve **`android-release`** workflow'larını başlatın.

---

## Adım 5 — iPhone'da TestFlight ile Kurulum ve Mağaza Gönderimi
1. `ios-release` tamamlandıktan 5–15 dakika sonra App Store Connect → **TestFlight** sekmesinde `1.1.0` sürümü görünür.
2. iPhone'unuza **TestFlight** uygulamasını indirip **`Internal Testers`** davetiyle **Nokto** oyununu anında telefonunuza kurup gerçek haptik, ses ve dokunmatik akışı test edin.
3. **Mağaza Görselleri & Bilgiler:**
   - **App Store Connect:**
     - **iPhone 6.7" / 6.9"** ekran görüntüleri
     - **iPad 13"** ekran görüntüleri (`TARGETED_DEVICE_FAMILY = "1,2"` hem iPhone hem iPad desteklediği için Apple tarafından zorunludur!)
     - 1024×1024 opak uygulama ikonu (`assets/branding/dots_app_icon_1024.png` — projeye gömülü)
     - Yaş derecelendirmesi **4+**, App Privacy → **Data Not Collected**
   - **Google Play Console:**
     - 512×512 ikon, 1024×500 özellik grafiği, telefon ekran görüntüleri
     - Data Safety → **No data collected or shared**
     - İçerik Derecelendirmesi → **PEGI 3 / Herkes**
4. Son kontroller tamamsa **Submit for Review** (Apple) ve **Closed Testing / Production** (Google Play) ile yayına alın!
