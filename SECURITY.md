# Güvenlik

## Açık bildirme

Bir güvenlik açığı bulduysan lütfen herkese açık bir *issue* açma. Bunun yerine GitHub'da bu deponun **Security → Report a vulnerability** sayfasından gizli olarak bildir. Mümkünse açığı yeniden üretme adımlarını ve etkilenen sürümü yaz.

> **English:** Please do not open a public issue for security problems. Report them privately via **Security → Report a vulnerability** on this repository.

Güvenlik düzeltmeleri her zaman en son sürüme yapılır.

## Uygulama neye erişir?

| Ne | Neden | Kapsam |
|---|---|---|
| **Otomasyon (Apple Events)**: Spotify, Müzik | Çalan şarkıyı okumak, çal/duraklat/ileri/geri | Sadece bu iki uygulama. Her biri için macOS ayrıca izin sorar. |
| **Yerel ağ**: `127.0.0.1:26538` | YouTube Music (th-ch) API'si | Adres koda sabit, değiştirilemez. Sadece YouTube Music uygulaması açıkken istek atılır. Proxy kullanılmaz. |
| **İnternet**: kapak resimleri | Spotify / YouTube kapaklarını indirmek | Sadece `https`. Sadece `scdn.co`, `spotifycdn.com`, `googleusercontent.com`, `ytimg.com`, `ggpht.com`. Çerez ve önbellek tutulmaz. |
| **Dosya**: `~/Library/Application Support/Plak/` | Widget'la paylaşılan durum ve kapak | Klasör `0700` izniyle oluşturulur. Widget bu klasörü sadece okuyabilir. |
| **Tercihler**: `local.plak.app` | Kaynak seçimi, YouTube Music erişim anahtarı | Widget erişemez. |

Uygulama başka hiçbir yere veri göndermez. Analitik, çökme raporu ya da güncelleme denetimi yoktur.

## Alınan önlemler

- **Hazır sürüm Developer ID ile imzalı ve Apple'ın noter onayından (notarization) geçmiş.** macOS açılışta imzayı doğrular; dosya sonradan değiştirilmişse uygulama açılmaz. Kaynaktan derlenen sürüm ad-hoc imzalıdır.
- **Hardened Runtime** açık. Release derlemesinde `get-task-allow` yok, bu yüzden başka bir süreç uygulamaya debugger bağlayıp kod enjekte edemez ve uygulamanın Otomasyon izinlerini devralamaz.
- **Widget sandbox içinde.** Tek ayrıcalığı paylaşılan klasörü salt okunur görebilmek.
- **AppleScript enjeksiyonu yok.** Betik metinleri koddaki sabitlerdir; müzik uygulamasından ya da dışarıdan gelen hiçbir veri betiğe eklenmez.
- **Kapak indirme:**
  - Sadece https ve izinli alan adları kabul edilir (`file:`, `data:` ve yerel adresler reddedilir).
  - Yönlendirmeler de aynı kurallarla denetlenir.
  - En fazla 10 MB indirilir.
  - Sadece JPEG/PNG/WebP/HEIC çözülür ve en fazla 50 megapiksel kabul edilir (resim bombasına karşı). Resim 360 piksele küçültülüp yeniden JPEG olarak yazılır.
- **Durum dosyası doğrulanır.** Widget kapak dosya adını sadece `artwork-XXXXXXXX.jpg` biçimindeyse kabul eder, klasör dışına çıkılamaz. Dosya boyutları sınırlıdır.
- **Widget → uygulama komutları** (Darwin bildirimleri) sadece çal/duraklat/ileri/geri yapabilir ve hız sınırlıdır.
- **URL şeması** (`plak://`) sadece iki zararsız komutu tanır: müzik uygulamasını öne getirmek ve yardımcıyı başlatmak. Geri kalan her şey yok sayılır.
- **YouTube Music:**
  - Erişim anahtarı sadece kullanıcı "Bağlan"a basınca ve YouTube Music'te onay verince alınır.
  - Anahtar biçimi doğrulanır, HTTP başlığına kontrolsüz veri yazılmaz.
  - Cevaplar 1 MB ile sınırlıdır.

## Bilinen sınırlar (tehdit modeli)

Bunlar tasarım gereği ya da macOS'un sağladığı imkânlarla çözülemeyen konular:

- **Aynı kullanıcı hesabında çalışan kötü amaçlı bir uygulama** paylaşılan klasöre yazabilir. Böylece widget'ta sahte bir şarkı adı gösterebilir. Ayrıca Darwin bildirimi göndererek çal/duraklat/ileri/geri yapabilir. Bundan fazlasını yapamaz: widget sadece okur, uygulama sadece bu dört komutu tanır.
- **YouTube Music erişim anahtarı** uygulama tercihlerinde düz metin olarak durur. Anahtar sadece YouTube Music'te çalmayı kontrol etmeye yarar. th-ch uygulaması da anahtarları imzaladığı gizli değeri kendi ayar dosyasında düz metin tutar, yani Anahtar Zinciri ek koruma sağlamazdı. Ad-hoc imzalı bir uygulamada Anahtar Zinciri her güncellemeden sonra parola da sorardı.
- **th-ch API sunucusu varsayılan olarak `0.0.0.0` adresini dinler**, yani yerel ağa açıktır. Ayrıca her web sayfasının erişimine izin veren CORS başlıkları gönderir. README'deki kurulumda `Hostname = 127.0.0.1` ve `Authorize at first request` ayarları bu yüzden önemli. Bu, th-ch uygulamasının davranışıdır; Plak bunu değiştiremez.

## Yeni bir müzik kaynağı eklerken

- Betik metinlerine dışarıdan gelen veri ekleme. Sabit metin kullan (`AppleScriptSource.send` bunun için `StaticString` alır).
- Kapak adresleri için kaynağa özel, olabildiğince dar bir alan adı listesi ver ve `ArtworkStore.download` kullan.
- Ağ bağlantısı gerekiyorsa sadece `https` ya da `127.0.0.1` kullan. Cevap boyutunu sınırla.
- Açık olmayan uygulamaya AppleScript gönderme; AppleScript uygulamayı kendiliğinden başlatır.
