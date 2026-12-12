# KocStream

**KocStream**, Apple Silicon Mac bilgisayarınızı yerel Wi-Fi ağı üzerinden herhangi bir tablete (iPad, Android tablet veya tarayıcı) **ikinci monitör** olarak bağlamanızı sağlayan, tamamen yerel (native) **Swift** ile yazılmış hafif bir macOS üst menü çubuğu uygulamasıdır.

Harici hiçbir sunucu, bulut servisi veya üçüncü parti kütüphane gerektirmez — Apple'ın yerleşik **ScreenCaptureKit**, **Metal GPU**, **CoreGraphics Virtual Display** ve **Network.framework** altyapılarını kullanır.

<p align="center">
  <img src="docs/screenshot.png" alt="KocStream Arayüzü" width="340" />
</p>

---

## Özellikler

- **Gerçek İkinci Ekran (Uzat) & Aynalama (Yinele):**
  - **Uzat (2. Ekran)** modunda macOS üzerinde sanal bir ikinci monitör (`CGVirtualDisplay`) oluşturur; fareyi ve pencereleri doğrudan tablete taşıyabilirsiniz.
  - **Yinele (Aynala)** modunda ana Mac ekranınızı tablete yansıtır.
- **Konum Seçimi:** İkinci ekranı Mac'inize göre **Sol**, **Sağ**, **Üst** veya **Alt** konuma anlık yerleştirebilirsiniz.
- **Otomatik Dikey / Yatay Mod:** Tableti dikey çevirdiğinizde sanal ikinci monitör gerçek dikey çözünürlüğe (ör. `1080×1920`, `1200×1600`) geçer — siyah bant olmadan gerçek dikey ekran deneyimi sunar. İsterseniz manuel **Yatay** veya **Dikey** sabitleyebilirsiniz.
- **Esnek Oran ve 1:1 Çözünürlükler:**
  - `16:9` (`1280×720`, `1600×900`, `1920×1080`, `2560×1440`)
  - `16:10` (`1280×800`, `1440×900`, `1920×1200`, `2560×1600`)
  - `4:3` (`1024×768`, `1280×960`, `1600×1200`, `2048×1536`)
  - `3:2` (`1200×800`, `1440×960`, `1800×1200`, `2160×1440`)
- **Düşük Gecikmeli GPU Yayın Motoru:** `ScreenCaptureKit` + `Metal CIContext` üzerinden kare bazlı yayın ve WebSocket akış kontrolü ile takılma/gecikme birikmeden akıcı görüntü.
- **Tablet Dokunmatik / Touchpad Kontrolü:**
  | Hareket | İşlev |
  |---|---|
  | Tek dokunuş | Sol tık |
  | Çift dokunuş | Çift tık |
  | Tek parmak sürükleme | Sürükle-bırak / metin seçme |
  | İki parmak dokunuş | Sağ tık |
  | İki parmak kaydırma | Doğal kaydırma (scroll) |
  | İki parmak açma / kapama (pinch) | Yakınlaştırma / uzaklaştırma (`Cmd +` / `Cmd -`) |
- **Üst Menü Çubuğu Deneyimi:** Sol tık ile ayar paneli ve **QR Kod**; sağ tık ile hızlı **Yayını Başlat / Durdur** ve **Çıkış** menüsü.
- **Oturum Açılışında Başlatma:** İsteğe bağlı olarak Mac açılışında otomatik başlatma ve yayını otomatik açma.

---

## Gereksinimler

- **macOS 13.0+** (Apple Silicon `arm64`)
- **Xcode Command Line Tools** (`swiftc` — tam Xcode kurulu olması gerekmez)
- Mac ile aynı yerel ağda (Wi-Fi) modern bir tarayıcıya sahip tablet veya cihaz

---

## Kolay Kurulum (Terminal Gerektirmez)

1. [**Releases sayfasından**](https://github.com/kocvolkan38/KocStream/releases/latest) **`KocStream-v1.0.1-arm64.dmg`** (veya `.zip`) dosyasını indirin.
2. `.dmg` dosyasına çift tıklayın ve **KocStream** simgesini **Applications (Uygulamalar)** klasörüne sürükleyip bırakın.
3. **Uygulamalar** klasöründen **KocStream**'i açın; uygulama sağ üst menü çubuğunda belirecektir.

### İlk Açılışta `"KocStream" Açılmadı` Uyarısı Çıkarsa

**KocStream** tamamen ücretsiz ve açık kaynaklı bir projedir; yıllık ücretli Apple Developer sertifikasıyla imzalanmadığı (*notarize* edilmediği) için macOS internetten indirilen tüm imzasız uygulamalarda olduğu gibi ilk açılışta güvenlik uyarısı gösterir. Uygulamanın tüm kaynak kodları bu repoda açıkça incelenebilir veya aşağıda anlatıldığı gibi kendi bilgisayarınızda derlenebilir.

Uygulamayı ilk kez açmak için (tek seferlik):

1. Ekranda çıkan **"KocStream" Açılmadı** uyarısında **"Bitti"** butonuna basın *(**Çöp Sepeti'ne Taşı** demeyin)*.
2. **Sistem Ayarları → Gizlilik ve Güvenlik** sayfasını açıp en aşağı kaydırın.
3. *"KocStream, Mac'inizi korumak için engellendi"* yazısının yanındaki **"Yine de Aç"** butonuna tıklayın ve Mac parolanızla veya Touch ID ile onaylayın.

> **Alternatif (Terminal ile tek satır):**
> ```bash
> xattr -cr /Applications/KocStream.app
> ```

---

## Geliştiriciler İçin: Kaynak Koddan Derleme

```bash
git clone https://github.com/kocvolkan38/KocStream.git
cd KocStream
chmod +x build.sh
./build.sh
```

`build.sh` betiği:
1. Tüm Swift kaynaklarını `arm64` için optimize derler,
2. Uygulama simgesini (`AppIcon.icns`) otomatik üretir,
3. `KocStream.app` paketini oluşturup yerel imzalar ve doğrudan `/Applications/KocStream.app` konumuna kurar.

Ardından Uygulamalar klasöründen veya Spotlight'tan **KocStream**'i başlatabilirsiniz.

---

## İlk Kullanım ve macOS İzinleri

Uygulama tamamen yerel ağda çalışır ve ilk kullanımda macOS'un standart iki iznine ihtiyaç duyar:

1. **Ekran Kaydı (Zorunlu):** *Sistem Ayarları → Gizlilik ve Güvenlik → Ekran ve Sistem Sesi Kaydı* üzerinden **KocStream**'i etkinleştirin.
2. **Erişilebilirlik (Dokunmatik / Mouse kontrolü için):** *Sistem Ayarları → Gizlilik ve Güvenlik → Erişilebilirlik* üzerinden **KocStream**'i etkinleştirin (menüdeki **İzin Ver** butonu sizi doğrudan ilgili sayfaya götürür).
3. **Yerel Ağ:** İlk açılışta gelen yerel ağ erişim uyarısını onaylayın.

---

## Mimari

```
Sources/
├── KocStreamApp.swift          # NSStatusItem (sol tık popover, sağ tık menü)
├── MenuBarView.swift           # SwiftUI üst bar ayar arayüzü & QR kod
├── StreamManager.swift         # Durum yönetimi, ayar kalıcılığı, ekran akışı
├── VirtualDisplayManager.swift # CGVirtualDisplay oluşturma, 1:1 mod & konumlandırma
├── VirtualDisplayBridge.h      # CGVirtualDisplay Objective-C köprüsü
├── ScreenCaptureEngine.swift   # ScreenCaptureKit + Metal GPU JPEG kodlama
├── Servers.swift               # Network.framework HTTP + WebSocket sunucusu ve tablet arayüzü
├── InputController.swift       # CGEvent tabanlı dokunmatik → mouse/scroll/zoom kontrolü
└── NetworkHelpers.swift        # Yerel IPv4 tespiti ve CoreImage QR kod üretici
```

---

## Lisans

Bu proje [MIT Lisansı](LICENSE) altında açık kaynaklı olarak yayınlanmıştır.
