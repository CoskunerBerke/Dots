# Dots (Connect Games) — App Store & Google Play Yayınlama Rehberi

Bu rehber, **Mac bilgisayar olmadan** Windows üzerinden **Dots** (`com.connectgames.dots`) oyununu hem **Apple App Store (iOS / TestFlight)** hem de **Google Play (Android)** mağazalarına yayınlamanız için adım adım hazırlanmıştır.

---

## Hazır Olan Teknik Altyapı
- **Bundle ID / Application ID:** `com.connectgames.dots` (Android & iOS uyumlu)
- **Apple Gizlilik Manifestosu:** `ios/Runner/PrivacyInfo.xcprivacy` (`NSPrivacyAccessedAPICategoryUserDefaults` / `CA92.1` Xcode projesine kayıtlı)
- **İhracat Şifreleme Beyanı:** `ios/Runner/Info.plist` içinde `ITSAppUsesNonExemptEncryption = false` tanımlı
- **Çevrimdışı Paketli Fontlar:** `assets/fonts/` içinde OFL lisanslı **Fredoka** ve **Nunito** statik `.ttf` dosyaları (uçak modunda sıfır gecikme)
- **Bulut CI/CD:** `codemagic.yaml` içinde `ios-release` (Mac mini M2 → TestFlight/App Store) ve `android-release` (`.aab` & `.apk` → Google Play) hazır
- **Gizlilik Politikası:** `docs/PRIVACY_POLICY.html` (Türkçe + İngilizce, GitHub Pages'e doğrudan yüklenmeye hazır)

---

## Adım 1 — Apple Developer Program Üyeliği (Mac Gerektirmez!)
1. iPhone'unuzda App Store'dan resmi **Apple Developer** uygulamasını indirin.
2. Apple Kimliğinizle giriş yapıp **Enroll Now** (Şimdi Kayıt Ol) adımlarını tamamlayın (yıllık 99 USD).
3. Hesap onaylandıktan sonra (genellikle 24–48 saat) [App Store Connect](https://appstoreconnect.apple.com) paneline giriş yapın:
   - **Certificates, Identifiers & Profiles → Identifiers** bölümünden `com.connectgames.dots` Bundle ID'sini oluşturun.
   - **Apps → + → New App** ile **Dots** (iOS, Primary Language: Turkish, Bundle ID: `com.connectgames.dots`, SKU: `connectgames-dots-001`) kaydını açın.
   - Oluşturulan uygulamanın **App Information → Apple ID** (10 haneli sayı) değerini not edin ve `codemagic.yaml` içindeki `APP_STORE_APPLE_ID` alanına yazın.
4. **App Store Connect API Key** oluşturun (Codemagic'in otomatik imzalama ve TestFlight yüklemesi için):
   - **Users and Access → Integrations → App Store Connect API → Generate API Key** (Role: **App Manager**).
   - **Issuer ID**, **Key ID** ve indirilen `.p8` dosyasını güvenli bir yerde saklayın.

---

## Adım 2 — Google Play Console Hesabı ve Android İmza Anahtarı
1. [Google Play Console](https://play.google.com/console) üzerinden geliştirici hesabı oluşturun (tek seferlik 25 USD).
2. Yeni uygulama oluşturun: Ad **Dots**, Varsayılan dil **Türkçe**, Tür **Oyun**, Ücretsiz.
3. Windows PowerShell'de tek seferlik Android yükleme anahtarını (keystore) üretin (JDK kurulu değilse Java 17/Temurin kurun):
   ```powershell
   keytool -genkey -v -keystore android/upload-keystore.jks `
     -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
4. `android/key.properties.example` dosyasını `android/key.properties` olarak kopyalayıp kendi şifrelerinizi yazın.
   - **Önemli:** `android/key.properties` ve `*.jks` dosyaları `.gitignore` içindedir; asla GitHub'a göndermeyin ve `upload-keystore.jks` dosyasının yedek kopyasını güvenli bir yerde saklayın!
5. Yerel signed `.aab` test derlemesi (isteğe bağlı):
   ```powershell
   flutter build appbundle --release
   ```

---

## Adım 3 — Gizlilik Politikasını GitHub Pages ile Ücretsiz Yayınlayın
Apple ve Google mağaza formları herkese açık bir HTTPS Gizlilik Politikası URL'si ister:
1. Projeyi GitHub'a yeni bir repository olarak gönderin:
   ```powershell
   git remote add origin https://github.com/<kullanici-adiniz>/dots.git
   git branch -M main
   git push -u origin main
   ```
2. GitHub repo ayarlarından **Settings → Pages → Source: Deploy from a branch (`main` / `/docs`)** seçeneğini etkinleştirin.
3. ~1 dakika sonra politikanız şu adreste yayında olur:
   `https://<kullanici-adiniz>.github.io/dots/PRIVACY_POLICY.html`
4. `docs/PRIVACY_POLICY.html` içindeki `support@connectgames.studio` adresini kendi gerçek destek e-postanızla güncelleyin ve bu URL'yi hem App Store Connect hem Google Play Console gizlilik alanlarına yapıştırın.

---

## Adım 4 — Codemagic ile Mac'siz iOS & Android Derleme
1. [Codemagic.io](https://codemagic.io) hesabınızı GitHub ile bağlayın (ücretsiz planda aylık 500 Mac mini M2 dakikası bulunur) ve `dots` deposunu seçin.
2. **iOS Kurulumu:**
   - **Teams → Integrations → App Store Connect** bölümüne `codemagic_app_store_connect` adıyla API Key (`.p8`, Key ID, Issuer ID) bilgilerinizi ekleyin.
   - Codemagic otomatik olarak Distribution sertifikası ve Provisioning Profile oluşturup `ios-release` akışında `.ipa` dosyasını imzalar ve doğrudan **TestFlight**'a yükler.
3. **Android Kurulumu:**
   - **Team / App Settings → Code signing identities → Android keystores** bölümüne `upload-keystore.jks` dosyanızı `connectgames_dots_keystore` referans adıyla yükleyin.
   - Google Cloud Console'dan oluşturduğunuz Play Console Service Account JSON dosyasını `google_play_credentials` grubunda `GCLOUD_SERVICE_ACCOUNT_CREDENTIALS` ortam değişkeni olarak ekleyin.
4. Codemagic'te **`ios-release`** ve **`android-release`** workflow'larını başlatın.

---

## Adım 5 — iPhone'da TestFlight ile Kurulum ve Mağaza Gönderimi
1. `ios-release` tamamlandıktan 5–15 dakika sonra App Store Connect → **TestFlight** sekmesinde `1.0.0` sürümü görünür.
2. iPhone'unuza **TestFlight** uygulamasını indirip **Internal Testers** grubundaki davetle **Dots** oyununu anında telefonunuza kurup gerçek haptik, ses ve dokunmatik akışı test edin.
3. **Mağaza Görselleri & Bilgiler:**
   - `App Store Connect` (iPhone 6.7" & 6.5" ekran görüntüleri, 1024×1024 uygulama ikonu, yaş derecelendirmesi **4+**, Gizlilik → **Data Not Collected**).
   - `Google Play Console` (512×512 ikon, 1024×500 özellik grafiği, Data Safety → **No data collected or shared**, İçerik Derecelendirmesi → **PEGI 3 / Herkes**).
4. Son kontroller tamamsa **Submit for Review** (Apple) ve **Production / Closed Testing** (Google Play) ile yayına alın!
