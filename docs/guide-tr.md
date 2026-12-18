![Usage — menü çubuğu ve Claude & Gemini ortak pop-up paneli.](hero.png)

# Usage — Türkçe Rehber

<p align="left">
  <a href="../README.md">← English README</a> &nbsp; · &nbsp;
  <a href="../llms.txt">Code map</a> &nbsp; · &nbsp;
  <a href="../CHANGELOG.md">Changelog</a>
</p>

**Usage**, **Claude** ve **Gemini** kullanım limitlerini tarayıcı sekmesi açmadan macOS menü çubuğundan canlı olarak izlemeni sağlayan hafif, tek dosyalık native bir macOS uygulamasıdır.

Menü çubuğunda yer kaplamaması için her platform tek harfle gösterilir — **`C`** Claude, **`G`** Gemini içindir (`C %92  G %70`) ve yalnızca kalan yüzdeler görünür. Etikete tıkladığında açılan ortak panelde hem **Claude** hem **Gemini** için 5 saatlik ve haftalık ilerleme halkalarını, sıfırlanmaya kalan geri sayımları (`↺ 2h 10m`, `↺ 1d 21h`) ve varsa Claude **Limit Resets** haklarını tek bakışta görürsün.

---

## Kurulum ve çalıştırma

Gereksinimler: **macOS 12.0+** ve **Xcode Command Line Tools** (`xcode-select --install`).

```sh
git clone https://github.com/kirmiziogluberkay/ai-usage.git
cd ai-usage
chmod +x run.sh
./run.sh
```

`run.sh` betiği [ai_usage.swift](../ai_usage.swift) dosyasını yerel olarak `Usage.app/Contents/MacOS/Usage` içine derler ve uygulamayı başlatır. Repoda önceden derlenmiş ikili dosya (binary) dağıtılmaz; kendi bilgisayarında kaynak koddan derlenir.

---

## İlk açılış ve giriş

1. **Claude:** İlk açılışta `claude.ai` giriş penceresi açılır (standart e-posta veya Google OAuth desteklenir). Giriş tamamlanınca pencere kapanır ve kullanım verileri akmaya başlar.
2. **Gemini:** Uygulama ilk açılışta sisteminde `agy` CLI kuruluysa otomatik olarak **Antigravity** kaynağını seçer; kurulu değilse **Gemini Web** (`gemini.google.com/usage`) modunda başlar.
   * **Gemini Web** modunda giriş yapmak için menü çubuğuna sağ tıklayıp **Sign in to Gemini** (veya panelin altındaki **Gemini In**) butonunu kullanabilirsin.

---

## Desteklenen kaynaklar

| Kaynak | Gösterdiği veriler | Kimlik doğrulama | Panel etiketi |
| --- | --- | --- | :---: |
| **Claude** | 5 saatlik ve haftalık kalan %, geri sayım, Limit Resets (`Full` / `Fable`) | Gömülü `WKWebView` oturumu | `REMAINING` |
| **Antigravity (`agy` CLI)** | *Gemini Models* 5 saatlik ve haftalık kalan % + geri sayım | Resmi `agy usage --json` komutu | `AGY` |
| **Gemini Web** | `gemini.google.com/usage` 5 saatlik ve haftalık kalan % + geri sayım | Gömülü `WKWebView` Google oturumu | `WEB` |
| **Gemini CLI** | `~/.gemini/oauth_creds.json` üzerinden Pro & Flash kotaları | Salt-okunur yerel OAuth token | `CLI` |

---

## Kontroller ve Ayarlar

* **Sol tık (`C %XX  G %XX`):** Ortak **CLAUDE & GEMINI** pop-up panelini açar/kapatır ve verileri yeniler.
* **Sağ tık:** **Refresh All**, **Sign out Claude**, **Sign out Gemini** (Web modunda giriş yapılmamışsa **Sign in to Gemini**), **Settings…** ve **Quit** menüsünü açar.
* **Settings (3 sekme):**
  * **General:** Yenileme aralığı (varsayılan 60 sn, en az 30 sn; Mac uyurken yenileme durur) ve kalan yüzdeye göre renk eşikleri (varsayılan: yeşil ≥ %70, sarı ≥ %45, turuncu ≥ %10, altı kırmızı).
  * **Claude:** Pop-up içinde **Limit Resets** kartlarını göster/gizle ve `Sign out Claude`.
  * **Gemini:** Menü çubuğu/panelde Gemini'yi aç/kapat, kaynak seçimi (`Antigravity` / `Gemini Web` / `Gemini CLI`) ve Web hesabı giriş/çıkış.

<p align="center">
  <img src="settings.png" width="760" alt="Usage Settings penceresi: General, Claude ve Gemini sekmeleri." />
  <br />
  <sub>3 sekmeli Ayarlar penceresi: ortak renk eşikleri, Claude seçenekleri ve Gemini kaynak seçimi.</sub>
</p>

---

## Gizlilik ve güvenlik

* **Arada sunucu yok:** Uygulamanın kendi analitiği, telemetrisi veya sunucusu yoktur. Kota istekleri doğrudan kendi Mac'inden `claude.ai`, `gemini.google.com`, `cloudcode-pa.googleapis.com` adreslerine veya yerel `agy` CLI'sine (o da Google'a bağlanır) gider. Giriş pencereleri sağlayıcıların giriş sayfalarını açar. WebKit içinde açılan sayfalar (claude.ai, Gemini, giriş sayfaları) tarayıcıdaki gibi kendi betiklerini çalıştırır.
* **Şifre/Keychain istemez:** Uygulama şifre istemez, saklamaz ve Keychain şifresi sormaz. Web oturumları, Safari'de olduğu gibi WebKit tarafından uygulamanın kendi veri deposunda (`~/Library/WebKit/io.github.kirmiziogluberkay.aiusage` ve `~/Library/HTTPStorages/io.github.kirmiziogluberkay.aiusage.binarycookies`) tutulur. Gemini CLI token'ı yalnızca okunur, yazılmaz.
* **Ayrıştırılmış çıkış:** Claude'dan çıkış yapmak yalnızca `claude.ai` verilerini, Gemini'den çıkış yapmak yalnızca Google/Gemini verilerini temizler.

---

## Sık karşılaşılan durumlar

* **`C %–` ve "No limit data: check account" görünüyor:** Planı olmayan bir hesapla giriş yapılmış (örneğin Google başka bir hesapla devam etmiş). Sağ tık → **Sign out Claude** ile çıkıp ücretli planının bağlı olduğu hesapla giriş yap.
* **"Offline" veya "Retrying" görünüyor:** claude.ai'ye ulaşılamadı ya da hata cevabı geldi; uygulama oturumu kapatmadan normal yenileme aralığında tekrar dener.
* **`agy CLI not found` yazıyor:** [Antigravity CLI](https://antigravity.google) kurulu değilse **Settings → Gemini → Source** içinden **Gemini Web** seçeneğine geçebilirsin.
* **Resmi olmayan API uyarısı:** Claude ve Gemini Web uç noktaları resmi/dokümante edilmiş API'ler değildir; Anthropic veya Google web arayüzünü değiştirirse geçici olarak güncellenmesi gerekebilir.
