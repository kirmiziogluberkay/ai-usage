![Usage — menü çubuğu ve Claude, Gemini & ChatGPT ortak pop-up paneli.](hero.png)

# Usage — Türkçe Rehber

<p align="left">
  <a href="../README.md">← English README</a> &nbsp; · &nbsp;
  <a href="../llms.txt">Code map</a> &nbsp; · &nbsp;
  <a href="../CHANGELOG.md">Changelog</a>
</p>

**Usage**, Claude, Gemini ve ChatGPT (Codex) için kalan kullanım yüzdelerini logoların yanında gösterir. Menü çubuğuna tıklayarak sıfırlanma sürelerini görebilirsin.

**ChatGPT · Codex** bölümü, `~/.codex/sessions` veya `$CODEX_HOME/sessions` içindeki son oturum kayıtlarından kota bilgisini okur. Menüde ilk geçerli kotayı, panelde iki kotaya kadar kalan yüzdeleri ve kayıt zamanını görürsün. Codex yeni kayıt oluşturdukça değerler güncellenir. Süresi dolan kotalar gizlenir. **Settings → ChatGPT** üzerinden bu özelliği kapatabilirsin.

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
   * **Gemini Web** modunda giriş yapmak için **Settings → Gemini → Sign in to Gemini** düğmesini kullanabilirsin.

---

## Desteklenen kaynaklar

| Kaynak | Gösterdiği veriler | Kimlik doğrulama | Panel etiketi |
| --- | --- | --- | :---: |
| **Claude** | 5 saatlik ve haftalık kalan %, geri sayım, Limit Resets (`Full` / `Fable`) | Gömülü `WKWebView` oturumu | — |
| **Antigravity (`agy` CLI)** | *Gemini Models* 5 saatlik ve haftalık kalan % + geri sayım | Resmi `agy usage --json` komutu | `AGY` |
| **Gemini Web** | `gemini.google.com/usage` 5 saatlik ve haftalık kalan % + geri sayım | Gömülü `WKWebView` Google oturumu | `WEB` |
| **Gemini CLI** | `~/.gemini/oauth_creds.json` üzerinden Pro & Flash kotaları | Salt-okunur yerel OAuth token | `CLI` |
| **ChatGPT · Codex** | `~/.codex/sessions` içindeki son Codex kaydından en fazla iki plan kotası (5 saatlik, haftalık) + geri sayım | Yok: yalnızca yerel Codex kayıtlarını okur | — |

---

## Kontroller ve Ayarlar

* **Sol tık (logolar ve kalan yüzdeler):** Claude, Gemini ve ChatGPT'nin ortak panelini açar ve verileri yeniler. Tekrar tıklayınca ya da panelin dışına tıklayınca panel kapanır.
* **Panelin altı:** **Settings** ve **Refresh** düğmeleri.
* **Sağ tık:** **Refresh All**, **Settings…** ve **Quit** menüsünü açar. Giriş ve çıkış işlemleri yalnızca **Settings** içinden yapılır.
* **Settings (4 sekme):**
  * **Görünüm** — Kotalar varsayılan olarak metinle gösterilir. Tüm servislerde halka görünümü için **Settings → General → Show quotas as rings instead of text** seçeneğini işaretleyip **Save** düğmesine bas.
  * **General:** Yenileme aralığı (varsayılan 60 sn, en az 30 sn; Mac uyurken yenileme durur) ve kalan yüzdeye göre renk eşikleri (varsayılan: yeşil ≥ %70, sarı ≥ %45, turuncu ≥ %10, altı kırmızı).
  * **Claude:** Pop-up içinde **Limit Resets** kartlarını göster/gizle ve `Sign out Claude`.
  * **Gemini:** Menü çubuğu/panelde Gemini'yi aç/kapat, kaynak seçimi (`Antigravity` / `Gemini Web` / `Gemini CLI`) ve Web hesabı giriş/çıkış.
  * **ChatGPT:** Menü çubuğu/panelde ChatGPT · Codex bölümünü aç/kapat ve Codex'e giriş/çıkış yap.

<p align="center">
  <img src="settings.png" width="900" alt="Usage Settings penceresi: General, Claude, Gemini ve ChatGPT sekmeleri." />
  <br />
  <sub>4 sekmeli Ayarlar penceresi: yenileme, görünüm ve renk eşikleri, Claude seçenekleri, Gemini kaynak seçimi ve ChatGPT anahtarı.</sub>
</p>

---

## Gizlilik ve güvenlik

* **Arada sunucu yok:** Uygulamanın kendi analitiği, telemetrisi veya sunucusu yoktur. Kota istekleri doğrudan kendi Mac'inden `claude.ai`, `gemini.google.com`, `cloudcode-pa.googleapis.com` adreslerine veya yerel `agy` CLI'sine (o da Google'a bağlanır) gider. Giriş pencereleri sağlayıcıların giriş sayfalarını açar. WebKit içinde açılan sayfalar (claude.ai, Gemini, giriş sayfaları) tarayıcıdaki gibi kendi betiklerini çalıştırır.
* **Şifre/Keychain istemez:** Uygulama şifre istemez, saklamaz ve Keychain şifresi sormaz. Web oturumları, Safari'de olduğu gibi WebKit tarafından uygulamanın kendi veri deposunda (`~/Library/WebKit/io.github.kirmiziogluberkay.aiusage` ve `~/Library/HTTPStorages/io.github.kirmiziogluberkay.aiusage.binarycookies`) tutulur. Gemini CLI token'ı yalnızca okunur, yazılmaz.
* **Codex yalnızca yerelden okunur:** ChatGPT bölümü son `~/.codex/sessions/*.jsonl` dosyalarının sonundaki kota kayıtlarını okur; mesaj metinlerini okumaz ve kota okurken ağa bağlanmaz. **Settings → ChatGPT** resmi `codex login` (tarayıcıda ChatGPT giriş sayfasını açar) veya `codex logout` (önce onay ister; bu Mac'teki Codex oturumunu, ChatGPT uygulamasındaki Codex dahil kapatır) komutunu çalıştırabilir; Usage Codex token'ını kendisi okumaz.
* **Ayrıştırılmış çıkış:** Claude'dan çıkış yapmak yalnızca `claude.ai` verilerini, Gemini'den çıkış yapmak yalnızca Google/Gemini verilerini temizler.

---

## Sık karşılaşılan durumlar

* **Claude'da `%–` ve "No limit data: check account" görünüyor:** Planı olmayan bir hesapla giriş yapılmış (örneğin Google başka bir hesapla devam etmiş). **Settings → Claude → Sign out Claude** ile çıkıp ücretli planının bağlı olduğu hesapla giriş yap.
* **"Offline" veya "Retrying" görünüyor:** claude.ai'ye ulaşılamadı ya da hata cevabı geldi; uygulama oturumu kapatmadan normal yenileme aralığında tekrar dener.
* **ChatGPT'de "Use Codex to refresh" yazıyor:** Güncel bir Codex kota kaydı bulunamadı. Codex'te herhangi bir iş çalıştır; değerler bir sonraki yenilemede gelir.
* **`agy CLI not found` yazıyor:** [Antigravity CLI](https://antigravity.google) kurulu değilse **Settings → Gemini → Source** içinden **Gemini Web** seçeneğine geçebilirsin.
* **Resmi olmayan API uyarısı:** Claude ve Gemini Web uç noktaları resmi/dokümante edilmiş API'ler değildir; ChatGPT bölümü de yerel Codex oturum kayıtlarının biçimine dayanır. Anthropic, Google veya OpenAI bunları değiştirirse uygulamanın güncellenmesi gerekebilir.
* **Bağımsız proje:** Usage resmi olmayan, bağımsız bir projedir; Anthropic, Google veya OpenAI ile bağlantılı değildir. Logolar yalnızca servisleri tanıtmak için gösterilir.
