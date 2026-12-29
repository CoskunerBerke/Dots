# Nokto (Connect Games) — v2 Ürün & Yol Haritası Notları

> Kayıt tarihi: 2026-12-30 (İlk gerçek iPhone TestFlight oynanışı sonrası Berke'nin ürün geri bildirimleri)

## 1. Tek Parça Sonsuz Saga Bölüm Akışı (1 → 500+ Bölüm)
- **Mevcut yapı kaldırılacak:** "10 kampanya bölümü + ayrı Sonsuz Mod" ayrımı kaldırılacak.
- **Yeni hedef yapı (Dream Games / Royal Match modeli):**
  - Oyun **Seviye 1**'den başlayıp kesintisiz biçimde **Seviye 100, 200, 300, 400, 500 ve sonsuza** kadar akacak.
  - Her bölüm numarası (`levelNumber`) deterministik (seed tabanlı) veya hibrit (ilk bölümler el yapımı + sonrası doğrulanmış deterministik jeneratör) olacak; yani her oyuncu için Seviye 47 aynı kaliteli, matematiksel olarak benzersiz/dengeli bulmaca olacak.
  - **Kademeli ve psikolojik akışa uygun zorluk eğrisi (Flow Channel):**
    - Seviye 1–5: `3×3` (4–5 sayı) — ısınma ve mekanik kavrama
    - Seviye 6–20: `4×4` (5–8 sayı) — akışa giriş
    - Seviye 21–60: `5×5` (6–10 sayı) — ana ritim, aralarda rahatlatıcı "nefes alma" bölümleri
    - Seviye 61–150: `5×5` ileri örgü + `6×6` giriş (7–12 sayı)
    - Seviye 151–500+: `6×6` / `7×7` (ve isteğe bağlı özel varyasyonlar / duvarlı koridorlar / rahatlatıcı dalgalı zorluk döngüsü — her 5–10 bölümde bir kolay rahatlatıcı bölüm + bir ustalık bölümü).
  - **Bölüm seçici (Level Picker):** Sayfalanmış veya bölüm gruplarına ayrılmış (1–50, 51–100, ...) hızlı gezilebilir saga haritası / liste.

## 2. Sağlam Yerel Veritabanı & Kesintisiz Devam (Persistence)
- Kullanıcı uygulamayı kapatıp tekrar açtığında **asla Seviye 1'den başlamayacak**:
  - En son oynadığı / açtığı aktif bölüm (`currentLevelNumber`) anında kaldığı yerden açılacak.
  - İsteğe bağlı olarak bölüm ortasında kapattıysa mevcut çizdiği yol (`inProgressPath`) ve geçen süre (`inProgressElapsedSeconds`) bile kaydedilip kaldığı hamleden devam ettirilecek.
  - **Veritabanı mimarisi:** Yüzlerce bölümün skorunu, en iyi süresini, ipucu sayısını, seri (streak) ve istatistiklerini güvenli, sürüm göçlü (migration destekli) ve bozulmaya dayanıklı bir yerel veritabanında (`sqflite` / SQLite) tutmak.
  - **İleride (v2.1+):** iCloud Key-Value / CloudKit (iOS) ve Google Play Games (Android) ile cihaz değiştirince ilerleme kaybetmeme.

## 3. Yarın Başlangıç Planı
1. SQLite tabanlı `NoktoDatabase` şeması + mevcut `SharedPreferences` verisinden otomatik geçiş (migration).
2. Deterministik 500+ (ve sonsuz) bölüm zorluk eğrisi motoru + `6×6` performanslı Hamiltonian çözücü/jeneratör doğrulaması.
3. Tek parça Saga arayüzü (Bölüm Seçici güncellemesi + kaldığı yerden anında devam).
4. Codex CLI denetimi → GitHub push → Codemagic ile yeni TestFlight build (iPhone'a otomatik güncelleme!).
