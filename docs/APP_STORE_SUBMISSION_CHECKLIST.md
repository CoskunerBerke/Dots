# Nokto — Apple App Store Connect Gönderim Kontrol Listesi (v1.1.0)

Bu dosya, **Nokto** (`com.connectgames.dots`, Apple ID: `6853873834`, Geliştirici: **Connect Games**) uygulamasını **Apple App Store Connect** üzerinden sıfır red riskiyle yayına göndermek için kopyala-yapıştır hazır tüm alanları ve doğrulama adımlarını içerir.

---

## 1. GitHub Pages URL Aktivasyonu (Gönderimden Önce 1 Dakika)
Apple App Review gönderim sırasında hem **Support URL** hem de **Privacy Policy URL** adreslerinin canlı olarak `HTTP 200` döndüğünü kontrol eder:
1. En güncel `main` dalını GitHub'a (`https://github.com/coskunerberke/Dots`) push edin.
2. GitHub deposunda **Settings → Pages → Build and deployment**:
   - **Source:** `Deploy from a branch`
   - **Branch:** `main` / `/docs` → **Save**
3. ~1 dakika sonra aşağıdaki iki URL'yi tarayıcıda açıp doğrulayın:
   - **Support URL:** `https://coskunerberke.github.io/Dots/`
   - **Privacy Policy URL:** `https://coskunerberke.github.io/Dots/PRIVACY_POLICY.html`

---

## 2. App Store Connect — Mağaza Metinleri (Türkçe / Primary Language: Turkish)

Tüm karakter sınırları Apple limitlerine göre doğrulanmıştır:

### App Name *(5 / 30 karakter)*
```text
Nokto
```

### Subtitle *(28 / 30 karakter)*
```text
Sakin 500 Bölümlü Sayı Akışı
```

### Promotional Text *(145 / 170 karakter)*
```text
500 özgün sayı akışı bulmacasıyla zihnini dinlendir. 2×2’den 7×7’ye dengeli zorluk, pentatonik marimba tınıları, tamamen çevrimdışı ve reklamsız.
```

### Description *(1.294 / 4.000 karakter)*
```text
Nokto, sade kuralları ve akıcı dokunuşuyla zihninizi dinlendiren bir sayı akışı bulmaca oyunudur.

Amaç nettir: 1 numaralı kareden başlayın, tahtadaki tüm boş kareleri doldurarak sayıları sırasıyla son numaraya kadar tek bir kesintisiz çizgide birleştirin. Acele yok, süre baskısı yok, dikkat dağıtan reklamlar yok.

ÖNE ÇIKAN ÖZELLİKLER
• 500 Özgün ve Doğrulanmış Bölüm: 2×2 başlangıç tahtalarından 7×7 ustalık tahtalarına kadar doğrusal ve dengeli zorluk artışı. Her bölümün matematiksel olarak tek bir çözümü vardır.
• Akıllı İpucu Sistemi: Sadece tek bir sabit yolu dayatmaz; çizdiğiniz alternatif yol hâlâ çözülebiliyorsa kendi hamlenizden devam eder, çıkmaza girdiyseniz yalnızca hatalı kısmı geri alıp sonraki adımı gösterir.
• Sakin Akustik Tasarım: Her bağlantıda uyumlu pentatonik marimba notaları ve hassas dokunsal titreşim geri bildirimi.
• %100 Çevrimdışı ve Güvenli Kayıt: İnternet bağlantısı veya hesap gerektirmez. Tamamladığınız bölümler, en iyi süreleriniz ve yarım bıraktığınız hamleler cihazınızda yerel olarak saklanır; uygulamayı kapatsanız bile kaldığınız kareden devam edersiniz.
• iPhone ve iPad Uyumlu: Hem dikey hem yatay ekran yönlerinde net ve rahat oyun alanı.

Kısa bir mola ya da akşam dinginliği için: 1’den başlayın, tüm kareleri birleştirin ve akışa katılın.
```

### Keywords *(92 / 100 karakter — virgülden sonra boşluk yok, başlık/alt başlık tekrarı yok)*
```text
bulmaca,zeka,mantık,çizgi,birleştirme,nokta,çevrimdışı,reklamsız,odak,akıl,puzzle,logic,oyun
```

### Mağaza Bağlantıları
- **Support URL:** `https://coskunerberke.github.io/Dots/`
- **Privacy Policy URL:** `https://coskunerberke.github.io/Dots/PRIVACY_POLICY.html`
- **Marketing URL (Opsiyonel):** `https://coskunerberke.github.io/Dots/`
- **Copyright:** `© 2026 Connect Games`
- **Version:** `1.1.0`

---

## 3. Kategoriler, Gizlilik ve Yaş Derecelendirmesi

### App Information → Category
- **Primary Category:** `Games`
  - **Primary Subcategory:** `Puzzle`
  - **Secondary Subcategory:** `Casual`
- **Content Rights:** `No` *(uygulama üçüncü taraf telifli içerik barındırmaz; tüm bulmacalar, sentezlenmiş sesler ve OFL lisanslı fontlar özgür/özgün içeriktir)*

### App Privacy
- **Privacy Policy URL:** `https://coskunerberke.github.io/Dots/PRIVACY_POLICY.html`
- **Data Collection:** `No, we do not collect data from this app`
- **Tracking:** Yok (`NSPrivacyTracking = false`, `PrivacyInfo.xcprivacy` içerisinde tanımlı)

### Age Rating
- Tüm içerik soruları: **`None` / `No`** (Şiddet, Kumar, Küfür, Korku, Tıbbi, Yetişkin içerik, Sınırsız Web Erişimi: **Hiçbiri**)
- **Sonuç:** **`4+`**
- **Made for Kids:** `No` *(genel kitleye yönelik 4+ bulmaca oyunu; ekstra Kids-category kısıtlamasına gerek yok)*

### Pricing and Availability
- **Price:** Free (`0,00 TL` / Tier 0)
- **Availability:** All Countries or Regions (veya tercih ettiğiniz ülkeler)

---

## 4. App Review Information (Apple İnceleme Ekibi İçin)

- **Sign-in required:** **`OFF` (İşaretsiz)** — Uygulamada üyelik veya giriş ekranı yoktur.
- **Contact Information:**
  - **Email:** `coskunerberke3@gmail.com`
  - **Name / Phone:** Geliştirici hesabınızdaki gerçek ad-soyad ve ulaşılabilir telefon numarası
- **Notes (Kopyala-Yapıştır İngilizce İnceleme Notu):**
```text
Nokto is a 100% offline single-player number-connect puzzle game by Connect Games featuring 500 built-in levels (2x2 through 7x7).

- No account, login, network access, in-app purchases, ads, or analytics SDKs are included.
- All progress (completed levels, personal best times/hints, and mid-puzzle resume state) is stored strictly locally on-device in SQLite (nokto.db) and standard UserDefaults (declared in PrivacyInfo.xcprivacy under CA92.1).
- How to test quickly:
  1. Launch into Level 1 (2x2) after the brief Connect Games intro splash (or tap to skip).
  2. Drag from tile 1 orthogonally through every cell in numerical order to complete a level and unlock the next.
  3. Tap the top level pill to browse all 500 levels organized in 50-level chapters.
  4. Bottom controls provide Undo (Geri Al), smart Hint (İpucu), and Reset (Sıfırla); top controls provide How-to-Play/Privacy Policy and Sound/Haptics toggles.
  5. Fully supports both iPhone and iPad in portrait and landscape orientations.
```

---

## 5. Ekran Görüntüleri (App Store Connect Zorunlu Boyutlar)
`TARGETED_DEVICE_FAMILY = "1,2"` olduğu için hem **iPhone** hem **iPad** ekran görüntüleri yüklenmelidir:
- **iPhone 6.9" Display** (`1320 × 2868` veya `1290 × 2796` — 3–5 adet):
  1. `2×2` veya `4×4` oyun tahtası çizim anı (canlı akış)
  2. `6×6` veya `7×7` renkli 16 noktalı ustalık tahtası + Akıllı İpucu
  3. 500 Bölümlü Bölüm Seçici (`1–50`..`451–500` sekmeleri)
  4. Bölüm Tamamlandı kutlama kartı
- **iPad 13" Display** (`2064 × 2752` veya `2048 × 2732` — en az 2–3 adet, dikey ve/veya yatay)

---

## 6. Teknik Uyumluluk Ön Kontrol Özeti (Doğrulandı)
- **`ios/Runner/Info.plist`:**
  - `CFBundleDisplayName` & `CFBundleName` = `Nokto`
  - `CFBundleDevelopmentRegion` = `tr`, `CFBundleLocalizations` = `["tr"]`
  - `ITSAppUsesNonExemptEncryption` = `false` (ihracat uyumluluk sorusunu otomatik geçer)
  - `UISupportedInterfaceOrientations` = Portrait + LandscapeLeft + LandscapeRight
  - `UISupportedInterfaceOrientations~ipad` = 4 yönün tamamı (`Portrait`, `PortraitUpsideDown`, `LandscapeLeft`, `LandscapeRight` — iPad multitasking uyumlu)
  - Kullanılmayan hiçbir kamera/mikrofon/konum/takip izni yok
- **`ios/Runner/PrivacyInfo.xcprivacy`:**
  - `NSPrivacyTracking` = `false`, `NSPrivacyCollectedDataTypes` = `[]`, `NSPrivacyAccessedAPICategoryUserDefaults` (`CA92.1`) tanımlı ve `Runner` Xcode `PBXResourcesBuildPhase` içine kayıtlı
  - Bağımlı iOS eklentileri (`sqflite_darwin`, `shared_preferences_foundation`, `path_provider_foundation`) kendi privacy manifestlerini barındırır
- **Uygulama İkonları (`AppIcon.appiconset`):**
  - 19/19 ikon dosyası mevcut, piksel boyutları `Contents.json` ile birebir eşleşiyor ve tamamı **opak RGB (`color_type=2`, alfa kanalı yok — ITMS-90717 uyumlu)**
- **Yayın Sürümü ve CI (`codemagic.yaml`):**
  - `APP_STORE_APPLE_ID = "6853873834"`, `BUNDLE_ID = "com.connectgames.dots"`, `--build-name=1.1.0`, Xcode `26`, `flutter analyze --no-fatal-infos` & `flutter test` kapılı.
