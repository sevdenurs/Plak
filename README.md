# Plak

Spotify, Apple Music ya da YouTube Music'te çalan şarkıyı macOS masaüstünde gösteren widget: kapak, şarkı/sanatçı, canlı ilerleme çubuğu, önceki / çal-duraklat / sonraki.

> **English:** Plak (Turkish for "vinyl record") is a macOS desktop widget + menu bar helper that shows what's playing in Spotify, Apple Music or YouTube Music (via the open-source [th-ch/youtube-music](https://github.com/th-ch/youtube-music) desktop app), with artwork, live progress and playback controls. The UI is in Turkish. Build with `./build.sh` (Xcode required). See [SECURITY.md](SECURITY.md) for the security model.

Gereken: macOS 14 (Sonoma) veya üstü ve şunlardan en az biri:

| Uygulama | Nasıl bağlanır | Ek kurulum |
|---|---|---|
| **Spotify** (masaüstü) | AppleScript | Yok |
| **Apple Music** (Müzik) | AppleScript | Yok |
| **YouTube Music** | th-ch/youtube-music uygulamasının yerel API'si | [Aşağıda](#youtube-music-kurulumu) |

Birden fazlası açıksa **o an çalan** gösterilir. Menüdeki **Kaynak** seçicisiyle tek bir uygulamaya sabitleyebilirsin.

## Kurulum

### Hazır sürümle (en kolayı)

**[Plak.zip'i indir](https://github.com/sevdenurs/Plak/releases/latest/download/Plak.zip)**, aç ve `Plak`'ı **Uygulamalar** klasörüne sürükle. Adım adım anlatım sitede: https://sevdenurs.github.io/Plak/

Uygulama Apple Developer ID ile imzalı ve Apple'ın noter onayından (notarization) geçmiş, macOS açarken engellemez. İstersen indirdiğin dosyanın SHA-256 değerini [sürüm notlarındaki](../../releases/latest) değerle karşılaştır:

```bash
shasum -a 256 ~/Downloads/Plak.zip
```

### Kaynaktan derleyerek

Xcode gerekir.

```bash
git clone https://github.com/sevdenurs/Plak.git
cd Plak
./build.sh
```

Uygulama derlenir, `~/Applications/Plak.app` olarak kurulur ve başlatılır. Menü çubuğunda ♪ simgesi çıkar. Kaynaktan derlenen sürüm ad-hoc imzalıdır; kendi bilgisayarında derlediğin için macOS engellemez.

> Bakımcılar için: imzalı ve noter onaylı sürüm paketi `scripts/release.sh` ile üretilir (gereken hazırlık betiğin başında yazıyor).

### Sonra

- macOS "Plak, Spotify'ı (ya da Müzik'i) kontrol etmek istiyor" diye sorarsa **İzin Ver**. İzin her uygulama için ayrı ayrı sorulur.
- Widget'ı eklemek için masaüstüne sağ tıkla → **Widget'ları Düzenle…** → aramaya **Plak** yaz → orta boy (ya da küçük) widget'ı masaüstüne sürükle.

## YouTube Music kurulumu

YouTube Music'in resmi Mac uygulaması yok. Plak, açık kaynak [YouTube Music masaüstü uygulamasının](https://github.com/th-ch/youtube-music) (th-ch) **API Server** eklentisiyle konuşur.

1. [th-ch/youtube-music](https://github.com/th-ch/youtube-music/releases) uygulamasını kur ve aç.
2. Uygulamanın menüsünde **Plugins (Eklentiler) → API Server [Beta]**'yı etkinleştir.
3. **Önemli, güvenlik için:** Aynı alt menüde ayarları şöyle yap:
   - **Hostname** → `127.0.0.1`
     Varsayılan değer `0.0.0.0`. Bu değerle API, aynı Wi-Fi'daki herkese açık olur. `127.0.0.1` sadece bu bilgisayardan erişime izin verir.
   - **Authorization strategy** → **Authorize at first request**
     **No authorization** seçme. O seçenekte bilgisayardaki herhangi bir uygulama, hatta tarayıcıda açtığın bir web sayfası bile YouTube Music'i kontrol edebilir.
4. Plak menüsünde **YouTube Music: izin gerekiyor** satırının altındaki **Bağlan**'a bas.
5. YouTube Music'te *"Allow plak (127.0.0.1) to access the API?"* penceresi açılır → **Allow**.

Port varsayılan olarak `26538`. Değiştirdiysen Plak'a da bildir:

```bash
defaults write local.plak.app youtubeMusicPort -int 26539
```

Bağlantıyı kaldırmak için menüden **Bağlantıyı kes**. Bu, Plak'taki erişim anahtarını siler. İzni YouTube Music tarafında da geri almak istersen, o uygulamanın ayar dosyasında (`~/Library/Application Support/YouTube Music/config.json`) API Server bölümündeki `authorizedClients` listesinden `plak`'ı sil.

## Nasıl çalışır

- **Yardımcı uygulama** (`App/`): menü çubuğunda çalışır.
  - Spotify ve Müzik'in yayınladığı "çalma durumu değişti" bildirimlerini dinler, şarkı bilgisini AppleScript ile okur.
  - YouTube Music açıksa yerel API'yi (127.0.0.1) yoklar.
  - Kapağı indirip küçültür ve hepsini `~/Library/Application Support/Plak/` klasörüne yazar. Sonra widget'ı yeniler.
- **Widget** (`Widget/`): sandbox içinde çalışır ve sadece o klasörü okur. Düğmeler yardımcı uygulamaya Darwin bildirimi gönderir, müzik uygulamasını yardımcı uygulama kontrol eder.
- Yardımcı uygulama kapalıysa widget "Plak kapalı – açmak için tıkla" gösterir. Menüdeki "Oturum açılışında başlat" açık olduğu sürece (varsayılan) bilgisayar açılınca kendiliğinden başlar.

Uygulamanın neye eriştiği, hangi ağ bağlantılarını yaptığı ve güvenlik önlemleri için bkz. [SECURITY.md](SECURITY.md).

## Geliştirme

```bash
./build.sh --no-install   # sadece derle (build/Release/Plak.app)
./Tests/run.sh            # güvenlik ve YouTube Music entegrasyon testleri
```

Testler uygulamayı başlatmaz ve müzik uygulamalarına dokunmaz. YouTube Music için 127.0.0.1'de sahte bir sunucu açarlar.

## Bilinen notlar

- **Uygulama klasörünün adı ASCII olmalı** (`Plak.app`). Ş, Ç, Ü gibi harfler içeren bir adla (ör. `Şarkı.app`) macOS widget'ı açamıyor ve widget galeride çıkmıyor (Unicode NFC/NFD uyuşmazlığı).
- İmza yerel (ad-hoc), geliştirici hesabı gerekmez. Bu yüzden macOS App Intents tarafında "teamId yok" uyarısı yazıyor. Widget düğmeleri henüz uçtan uca denenmedi. Çalışmazsa çözüm: düğmeleri bağlantı (URL) tıklamasıyla çalıştırmak ya da kendi Apple ID'nle imzalamak.
- macOS, arka plandaki uygulamaların widget yenileme sıklığını sınırlayabilir. İlerleme çubuğu ve süreler her durumda canlı akar.
- Apple Music'te kütüphanende olmayan (sadece akıştan çalınan) bazı şarkılarda Müzik uygulaması kapağı AppleScript'e vermiyor. O durumda kapak yerine nota simgesi çıkar.
- Tarayıcıda (music.youtube.com) çalan YouTube Music desteklenmiyor. Bunun için tarayıcıda "Apple Events'ten JavaScript'e izin ver" ayarını açmak gerekirdi; bu ayar her uygulamanın açık tüm sekmelerinde (banka dahil) kod çalıştırabilmesi demek. Her uygulamayı görmek için gereken sistem servisi (MediaRemote) de macOS 15.4'ten beri üçüncü parti uygulamalara kapalı.

## Kaldırma

Menüden **Çık**, sonra:

```bash
rm -rf ~/Applications/Plak.app "$HOME/Library/Application Support/Plak"
defaults delete local.plak.app   # tercihler ve YouTube Music erişim anahtarı
```

## Lisans

[MIT](LICENSE)

Spotify, Apple Music ve YouTube Music kendi sahiplerinin ticari markalarıdır. Bu proje bu şirketlerle bağlantılı değildir.
