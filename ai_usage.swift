import AppKit
import Foundation
import WebKit

// MARK: - Constants

setvbuf(stdout, nil, _IOLBF, 0)
let CLAUDE_BASE = "https://claude.ai"
let GEMINI_BASE = "https://gemini.google.com"

private func displayDateFormatter(_ format: String) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = format
    return formatter
}

// MARK: - Models

enum GeminiSource: String {
    case antigravity = "antigravity"
    case web = "web"
    case cli = "cli"

    var badge: String {
        switch self {
        case .antigravity: return "AGY"
        case .web:         return "WEB"
        case .cli:         return "CLI"
        }
    }
}

struct UsageData {
    let fiveHour: Double
    let fiveHourResetsAt: Date?
    let sevenDay: Double
    let sevenDayResetsAt: Date?
    var primaryTitle: String = "5-HOUR LIMIT"
    var secondaryTitle: String = "WEEKLY LIMIT"
}

struct LimitReset {
    let name: String
    let expiresAt: Date
}

// MARK: - Claude Service (WKWebView based, no cookie issues)

class ClaudeService: NSObject, WKNavigationDelegate {
    static let noLimitDataCode = 2
    let webView: WKWebView
    var orgId: String?
    private var navCompletion: ((Bool) -> Void)?

    override init() {
        webView = WKWebView(frame: .zero)
        super.init()
        webView.navigationDelegate = self
    }

    // Load claude.ai; on completion report whether we are logged in (not on the login page)
    func loadHome(completion: @escaping (_ loggedIn: Bool) -> Void) {
        navCompletion = completion
        webView.load(URLRequest(url: URL(string: CLAUDE_BASE)!))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let cb = navCompletion else { return }
        navCompletion = nil
        let url = webView.url?.absoluteString ?? ""
        let loggedIn = !url.contains("/login") && !url.contains("/auth")
        cb(loggedIn)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navCompletion?(false); navCompletion = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        navCompletion?(false); navCompletion = nil
    }

    // fetch('/api/organizations') — uses the WebView's own session.
    // Completion: (orgId, signedOut). signedOut is true when the server answered but gave no organization
    // (session expired or not signed in); false on network/JS errors, which are worth retrying.
    func fetchOrgId(completion: @escaping (String?, Bool) -> Void) {
        let js = "const r = await fetch('/api/organizations'); return await r.json();"
        webView.callAsyncJavaScript(js, arguments: [:], in: nil, in: .defaultClient) { result in
            switch result {
            case .failure(let e):
                print("[OrgID] error:", e)
                completion(nil, false)
            case .success(let val):
                // An account can have several organizations (e.g. a paid one and a chat-only one);
                // prefer the one with the most capabilities, which is the one holding the plan.
                guard let orgs = val as? [[String: Any]],
                      let best = orgs.max(by: { Self.capabilityCount($0) < Self.capabilityCount($1) }),
                      let id = best["uuid"] as? String ?? best["id"] as? String else {
                    completion(nil, true); return
                }
                completion(id, false)
            }
        }
    }

    private static func capabilityCount(_ org: [String: Any]) -> Int {
        (org["capabilities"] as? [Any])?.count ?? 0
    }

    private static func isValidOrgId(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 128 && id.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_"
        }
    }

    func fetchUsage(completion: @escaping (Result<UsageData, Error>) -> Void) {
        guard let id = orgId, Self.isValidOrgId(id) else {
            completion(.failure(svcError("No org ID"))); return
        }
        let js = "const r = await fetch('/api/organizations/' + encodeURIComponent(orgId) + '/usage'); return await r.json();"
        webView.callAsyncJavaScript(js, arguments: ["orgId": id], in: nil, in: .defaultClient) { result in
            switch result {
            case .failure(let e):
                print("[Usage] JS error:", e)
                completion(.failure(e))
            case .success(let val):
                guard let json = val as? [String: Any] else {
                    print("[Usage] unexpected:", String(describing: val))
                    completion(.failure(svcError("Parse error")))
                    return
                }
                func pct(_ key: String) -> Double? {
                    let o = json[key] as? [String: Any]
                    return (o?["utilization_precise"] as? Double) ?? (o?["utilization"] as? Double)
                }
                func resetDate(_ key: String) -> Date? {
                    // resets_at may come with or without fractional seconds
                    guard let s = (json[key] as? [String: Any])?["resets_at"] as? String else { return nil }
                    return parseISO8601Date(s)
                }
                // No limit data at all usually means the wrong account (e.g. one without a plan);
                // report it instead of showing a misleading 0% used / 100% left.
                guard let five = pct("five_hour"), let seven = pct("seven_day") else {
                    completion(.failure(NSError(domain: "Claude", code: ClaudeService.noLimitDataCode,
                        userInfo: [NSLocalizedDescriptionKey: "No limit data: check account"])))
                    return
                }
                completion(.success(UsageData(
                    fiveHour: five,
                    fiveHourResetsAt: resetDate("five_hour"),
                    sevenDay: seven,
                    sevenDayResetsAt: resetDate("seven_day")
                )))
            }
        }
    }
}

extension ClaudeService {
    // cedar_ember.grants in the /usage response: available limit-reset entitlements
    func fetchResets(completion: @escaping ([LimitReset]) -> Void) {
        guard let id = orgId, Self.isValidOrgId(id) else { completion([]); return }
        let js = "const r = await fetch('/api/organizations/' + encodeURIComponent(orgId) + '/usage?cedar_ember=1&skip_spend=1'); return await r.json();"
        webView.callAsyncJavaScript(js, arguments: ["orgId": id], in: nil, in: .defaultClient) { result in
            guard case .success(let val) = result,
                  let json = val as? [String: Any],
                  let grants = (json["cedar_ember"] as? [String: Any])?["grants"] as? [[String: Any]] else {
                completion([]); return
            }
            let now = Date()
            var list: [LimitReset] = []
            for g in grants {
                guard let endStr = g["ends_at"] as? String, let end = parseISO8601Date(endStr), end > now else { continue }
                if let st = (g["starts_at"] as? String).flatMap(parseISO8601Date), st > now { continue }
                if g["paused"] as? Bool == true { continue }
                let left = (g["resets_left"] as? Int) ?? 1
                let name = (g["gives_back_weekly"] as? Bool == true) ? "Fable reset" : "Full reset"
                for _ in 0..<max(0, left) { list.append(LimitReset(name: name, expiresAt: end)) }
            }
            print("[Resets] \(list.count) reset entitlements found")
            completion(list.sorted { $0.expiresAt < $1.expiresAt })
        }
    }
}

private func svcError(_ msg: String) -> Error {
    NSError(domain: "Claude", code: -1, userInfo: [NSLocalizedDescriptionKey: msg])
}

private func displayError(_ error: Error) -> String {
    let nsError = error as NSError
    // Only the app's own errors have English descriptions on every system.
    if nsError.domain == "Claude" { return nsError.localizedDescription }
    if nsError.domain == NSURLErrorDomain {
        switch nsError.code {
        case NSURLErrorNotConnectedToInternet: return "Offline"
        case NSURLErrorTimedOut: return "Request timed out"
        default: return "Network error (\(nsError.code))"
        }
    }
    return "Could not load usage (\(nsError.code))"
}

private func parseISO8601Date(_ s: String) -> Date? {
    let f1 = ISO8601DateFormatter()
    f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f1.date(from: s) { return d }
    let f2 = ISO8601DateFormatter()
    f2.formatOptions = [.withInternetDateTime]
    return f2.date(from: s)
}

private func isTrustedHost(_ url: URL?, expected: String) -> Bool {
    guard let url, url.scheme?.lowercased() == "https",
          let host = url.host?.lowercased() else { return false }
    return host == expected
}

private func isAllowedAuthURL(_ url: URL?) -> Bool {
    guard let url else { return true } // empty/about:blank popups are allowed for OAuth redirects
    if url.scheme?.lowercased() == "about" { return true }
    guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
    // Google hosts that serve user content are never part of a sign-in flow
    let deniedHosts = ["sites.google.com", "docs.google.com", "drive.google.com", "script.google.com"]
    if deniedHosts.contains(host) { return false }
    // accounts.youtube.com is used by Google sign-in to set its session
    if host == "accounts.youtube.com" { return true }
    let allowedSuffixes = ["claude.ai", "anthropic.com", "google.com", "apple.com", "microsoftonline.com", "okta.com", "auth0.com"]
    return allowedSuffixes.contains { host == $0 || host.hasSuffix("." + $0) }
}

// Top-level navigations in sign-in windows stay on sign-in hosts; any other https link opens in the default browser.
private func authNavigationPolicy(_ action: WKNavigationAction) -> WKNavigationActionPolicy {
    guard action.targetFrame?.isMainFrame ?? true else { return .allow }
    if isAllowedAuthURL(action.request.url) { return .allow }
    if let url = action.request.url, url.scheme?.lowercased() == "https" {
        NSWorkspace.shared.open(url)
    }
    return .cancel
}

private func hasGoogleAuthCookie(in store: WKWebsiteDataStore, completion: @escaping (Bool) -> Void) {
    store.httpCookieStore.getAllCookies { cookies in
        let authNames: Set<String> = ["SAPISID", "__Secure-1PSID", "__Secure-1PAPISID", "__Secure-3PSID", "SID"]
        let found = cookies.contains { c in
            let dom = c.domain.lowercased()
            return (dom == ".google.com" || dom == "google.com" || dom == "gemini.google.com" || dom == ".gemini.google.com")
                && authNames.contains(c.name)
                && !c.value.isEmpty
        }
        DispatchQueue.main.async { completion(found) }
    }
}

// MARK: - Gemini Web Service (WKWebView based, gemini.google.com/usage)

class GeminiWebService: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    var isLoggedIn: Bool = false
    private var navCompletion: ((Bool) -> Void)?
    private var lastPageLoadAt: Date = .distantPast

    override init() {
        webView = WKWebView(frame: .zero)
        super.init()
        webView.navigationDelegate = self
    }

    func loadUsagePage(completion: @escaping (_ loggedIn: Bool) -> Void) {
        navCompletion = completion
        lastPageLoadAt = Date()
        webView.load(URLRequest(url: URL(string: "\(GEMINI_BASE)/usage")!))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let cb = navCompletion else { return }
        navCompletion = nil
        lastPageLoadAt = Date()
        let urlStr = webView.url?.absoluteString ?? ""
        let urlOk = isTrustedHost(webView.url, expected: "gemini.google.com")
            && !urlStr.contains("/signin") && !urlStr.contains("ServiceLogin")
        guard urlOk else {
            isLoggedIn = false
            cb(false)
            return
        }
        // gemini.google.com can show a guest page without signing in, so verify the real Google session cookie
        hasGoogleAuthCookie(in: webView.configuration.websiteDataStore) { [weak self] hasCookie in
            self?.isLoggedIn = hasCookie
            cb(hasCookie)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        isLoggedIn = false
        navCompletion?(false); navCompletion = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        isLoggedIn = false
        navCompletion?(false); navCompletion = nil
    }

    func fetchUsage(completion: @escaping (Result<UsageData, Error>) -> Void) {
        let justLoaded = Date().timeIntervalSince(lastPageLoadAt) < 6.0
        runFetchJS(allowWait: justLoaded, allowReload: true, completion: completion)
    }

    private func runFetchJS(allowWait: Bool, allowReload: Bool, completion: @escaping (Result<UsageData, Error>) -> Void) {
        let js = """
        const extractFromText = (raw) => {
          if (!raw || typeof raw !== 'string') return null;

          // Normalize double/single escaped JSON if embedded inside a JS string literal
          const variants = [raw];
          if (raw.indexOf('\\\\"GXU_') !== -1 || raw.indexOf('\\\\"getUsageInfo\\\\"') !== -1) {
            variants.push(raw.replace(/\\\\"/g, '"').replace(/\\\\\\\\/g, '\\\\'));
          }

          for (const txt of variants) {
            // 1) Collect all "pools":[...] arrays
            const allPoolArrays = [];
            let idx = 0;
            while (true) {
              const p = txt.indexOf('"pools":', idx);
              if (p === -1) break;
              idx = p + 8;
              const start = txt.indexOf('[', p);
              if (start === -1 || start - p > 20) continue;
              let depth = 0, inStr = false, esc = false, end = -1;
              for (let i = start; i < txt.length && i < start + 40000; i++) {
                const ch = txt[i];
                if (inStr) {
                  if (esc) { esc = false; }
                  else if (ch === '\\\\') { esc = true; }
                  else if (ch === '"') { inStr = false; }
                } else {
                  if (ch === '"') { inStr = true; }
                  else if (ch === '[') { depth++; }
                  else if (ch === ']') { depth--; if (depth === 0) { end = i; break; } }
                }
              }
              if (end > start) {
                try {
                  const arr = JSON.parse(txt.slice(start, end + 1));
                  if (Array.isArray(arr) && arr.length > 0 && JSON.stringify(arr).indexOf('percentageUsed') !== -1) {
                    allPoolArrays.push(arr);
                  }
                } catch (e) {}
              }
            }
            if (allPoolArrays.length > 0) {
              return { pools: allPoolArrays[0], allPoolArrays: allPoolArrays };
            }

            // 2) Regex fallback around GXU_FIVE_HOURLY / GXU_WEEKLY
            const pools = [];
            for (const key of ['GXU_FIVE_HOURLY', 'GXU_WEEKLY']) {
              const kPos = txt.indexOf(key);
              if (kPos === -1) continue;
              const slice = txt.slice(Math.max(0, kPos - 300), Math.min(txt.length, kPos + 600));
              const pctM = slice.match(/"percentageUsed"\\s*:\\s*([0-9]+(?:\\.[0-9]+)?)/);
              const refM = slice.match(/"windowRefreshesAt"\\s*:\\s*(?:"([^"]+)"|([0-9]+))/);
              if (pctM) {
                pools.push({
                  id: key,
                  percentageUsed: parseFloat(pctM[1]),
                  windowRefreshesAt: refM ? (refM[1] || Number(refM[2])) : null
                });
              }
            }
            if (pools.length > 0) return { pools: pools };
          }
          return null;
        };

        // 1) Fetch fresh HTML/SSR (use the existing DOM on first load, refresh with GET /usage on later polls)
        let htmlText = '';
        if (allowWait) {
          htmlText = Array.from(document.scripts || []).map(s => s.textContent || '').join('\\n');
          const parsedDom = extractFromText(htmlText);
          if (parsedDom) return { ok: true, source: 'ssr_dom', data: parsedDom };
        }

        try {
          const r = await fetch('/usage', { method: 'GET', credentials: 'include', cache: 'no-store' });
          if (r.ok) {
            const freshHtml = await r.text();
            const parsedFresh = extractFromText(freshHtml);
            if (parsedFresh) return { ok: true, source: 'ssr_fetch', data: parsedFresh };
            htmlText = freshHtml;
          }
        } catch (e) {}

        return { ok: false };
        """

        webView.callAsyncJavaScript(js, arguments: ["allowWait": allowWait], in: nil, in: .defaultClient) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let e):
                completion(.failure(e))
            case .success(let val):
                let resp = val as? [String: Any]
                if let data = resp?["data"], let usage = Self.parseUsageJSON(data) {
                    completion(.success(usage))
                    return
                }

                if allowReload {
                    self.loadUsagePage { [weak self] loggedIn in
                        guard let self, loggedIn else {
                            completion(.failure(svcError("Sign in")))
                            return
                        }
                        self.runFetchJS(allowWait: true, allowReload: false, completion: completion)
                    }
                } else {
                    completion(.failure(svcError("No usage data")))
                }
            }
        }
    }

    static func parseUsageJSON(_ root: Any) -> UsageData? {
        guard let pools = findPools(in: root), !pools.isEmpty else { return nil }

        var fivePct: Double = 0
        var fiveReset: Date? = nil
        var weekPct: Double = 0
        var weekReset: Date? = nil
        var foundAny = false

        // percentageUsed is normally a 0.0...1.0 fraction (0.36 = 36%). Decide the scale once per response:
        // only if some pool is above 1 are the values percentages, so a 1.0 fraction is 100%, not 1%.
        let rawValues = pools.compactMap { ($0["percentageUsed"] as? NSNumber)?.doubleValue }
        let scale = rawValues.contains { $0 > 1.0 } ? 1.0 : 100.0
        func toPercent(_ r: Double) -> Double { max(0, min(100, r * scale)) }

        for pool in pools {
            let id = ((pool["id"] as? String) ?? (pool["poolType"] as? String) ?? (pool["type"] as? String) ?? "").uppercased()
            let rawUsed: Double
            if let d = pool["percentageUsed"] as? Double { rawUsed = d }
            else if let n = pool["percentageUsed"] as? NSNumber { rawUsed = n.doubleValue }
            else { continue }
            let used = toPercent(rawUsed)

            let refreshRaw: Any? = (pool["gxu"] as? [String: Any])?["windowRefreshesAt"] ?? pool["windowRefreshesAt"]
            let resetDate = parseRefreshDate(refreshRaw)

            if id.contains("FIVE_HOUR") {
                fivePct = used
                fiveReset = resetDate
                foundAny = true
            } else if id.contains("WEEKLY") {
                weekPct = used
                weekReset = resetDate
                foundAny = true
            }
        }

        if !foundAny {
            // If the pool names changed, use the first two pools
            if let first = pools.first, let n = first["percentageUsed"] as? NSNumber {
                let r = n.doubleValue
                fivePct = toPercent(r)
                fiveReset = parseRefreshDate((first["gxu"] as? [String: Any])?["windowRefreshesAt"] ?? first["windowRefreshesAt"])
                foundAny = true
            }
            if pools.count > 1, let n = pools[1]["percentageUsed"] as? NSNumber {
                let r = n.doubleValue
                weekPct = toPercent(r)
                weekReset = parseRefreshDate((pools[1]["gxu"] as? [String: Any])?["windowRefreshesAt"] ?? pools[1]["windowRefreshesAt"])
            }
        }

        guard foundAny else { return nil }
        return UsageData(
            fiveHour: fivePct,
            fiveHourResetsAt: fiveReset,
            sevenDay: weekPct,
            sevenDayResetsAt: weekReset,
            primaryTitle: "5-HOUR LIMIT",
            secondaryTitle: "WEEKLY LIMIT"
        )
    }

    private static func findPools(in obj: Any) -> [[String: Any]]? {
        if let dict = obj as? [String: Any] {
            if let pools = dict["pools"] as? [[String: Any]], !pools.isEmpty {
                return pools
            }
            for (_, v) in dict {
                if let found = findPools(in: v) { return found }
            }
        } else if let arr = obj as? [Any] {
            for item in arr {
                if let found = findPools(in: item) { return found }
            }
        }
        return nil
    }

    private static func parseRefreshDate(_ raw: Any?) -> Date? {
        if let s = raw as? String {
            return parseISO8601Date(s)
        }
        if let n = raw as? NSNumber {
            let v = n.doubleValue
            return Date(timeIntervalSince1970: v > 1e12 ? v / 1000.0 : v)
        }
        return nil
    }
}

// MARK: - Gemini CLI Service (~/.gemini/oauth_creds.json + cloudcode-pa.googleapis.com)

class GeminiCLIService {
    private var cachedProjectId: String?

    private func loadAccessToken() -> (token: String?, expired: Bool) {
        let credsURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".gemini/oauth_creds.json")
        guard let data = try? Data(contentsOf: credsURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = json["access_token"] as? String, !token.isEmpty else {
            return (nil, false)
        }
        if let expiry = json["expiry_date"] as? Double {
            let expDate = Date(timeIntervalSince1970: expiry > 1e12 ? expiry / 1000.0 : expiry)
            if expDate < Date() {
                return (token, true)
            }
        }
        return (token, false)
    }

    func fetchUsage(completion: @escaping (Result<UsageData, Error>) -> Void) {
        let (tokenOpt, expired) = loadAccessToken()
        guard let token = tokenOpt else {
            completion(.failure(svcError("No CLI login")))
            return
        }

        let proceedWithProject: (String?) -> Void = { [weak self] projectId in
            self?.retrieveUserQuota(token: token, projectId: projectId) { res in
                if case .failure = res, expired {
                    completion(.failure(svcError("CLI token expired")))
                } else {
                    completion(res)
                }
            }
        }

        if let pid = cachedProjectId {
            proceedWithProject(pid)
        } else {
            loadCodeAssist(token: token) { [weak self] pid in
                self?.cachedProjectId = pid
                proceedWithProject(pid)
            }
        }
    }

    private func loadCodeAssist(token: String, completion: @escaping (String?) -> Void) {
        guard let url = URL(string: "https://cloudcode-pa.googleapis.com/v1internal:loadCodeAssist") else {
            completion(nil); return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "metadata": [
                "ideType": "IDE_UNSPECIFIED",
                "platform": "PLATFORM_UNSPECIFIED",
                "pluginType": "GEMINI"
            ]
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: req) { data, _, _ in
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                completion(nil); return
            }
            if let s = json["cloudaicompanionProject"] as? String, !s.isEmpty {
                completion(s)
            } else if let obj = json["cloudaicompanionProject"] as? [String: Any],
                      let id = obj["id"] as? String, !id.isEmpty {
                completion(id)
            } else {
                completion(nil)
            }
        }.resume()
    }

    private func retrieveUserQuota(token: String, projectId: String?, completion: @escaping (Result<UsageData, Error>) -> Void) {
        guard let url = URL(string: "https://cloudcode-pa.googleapis.com/v1internal:retrieveUserQuota") else {
            completion(.failure(svcError("Invalid URL"))); return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = projectId.map { ["project": $0] } ?? [:]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: req) { data, resp, err in
            if let err {
                completion(.failure(err)); return
            }
            if let http = resp as? HTTPURLResponse, http.statusCode == 401 || http.statusCode == 403 {
                completion(.failure(svcError("CLI token expired"))); return
            }
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let buckets = json["buckets"] as? [[String: Any]], !buckets.isEmpty else {
                completion(.failure(svcError("No CLI quota"))); return
            }

            var proMinRem: Double? = nil
            var proReset: Date? = nil
            var flashMinRem: Double? = nil
            var flashReset: Date? = nil

            var fallbackRem: [(Double, Date?)] = []

            for b in buckets {
                let modelId = (b["modelId"] as? String ?? "").lowercased()
                // Include only Gemini models (exclude Claude and other models)
                guard modelId.contains("gemini") else { continue }
                let resetTime = (b["resetTime"] as? String).flatMap { parseISO8601Date($0) }
                let remFrac: Double
                if let n = b["remainingFraction"] as? NSNumber {
                    remFrac = max(0, min(1, n.doubleValue))
                } else {
                    // Proto3 omits 0.0 when exhausted if resetTime is present
                    remFrac = resetTime != nil ? 0.0 : 1.0
                }
                fallbackRem.append((remFrac, resetTime))

                if modelId.contains("pro") {
                    if proMinRem == nil || remFrac < proMinRem! {
                        proMinRem = remFrac
                        proReset = resetTime
                    }
                } else if modelId.contains("flash") {
                    if flashMinRem == nil || remFrac < flashMinRem! {
                        flashMinRem = remFrac
                        flashReset = resetTime
                    }
                }
            }

            if proMinRem == nil, let first = fallbackRem.first {
                proMinRem = first.0; proReset = first.1
            }
            if flashMinRem == nil, fallbackRem.count > 1 {
                flashMinRem = fallbackRem[1].0; flashReset = fallbackRem[1].1
            }

            let proUsed = (1.0 - (proMinRem ?? 1.0)) * 100.0
            let flashUsed = (1.0 - (flashMinRem ?? 1.0)) * 100.0

            completion(.success(UsageData(
                fiveHour: proUsed,
                fiveHourResetsAt: proReset,
                sevenDay: flashUsed,
                sevenDayResetsAt: flashReset,
                primaryTitle: "PRO QUOTA",
                secondaryTitle: "FLASH QUOTA"
            )))
        }.resume()
    }
}

// MARK: - Antigravity Quota Service (official `agy usage --json` CLI)

private func findAgyExecutable() -> String? {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let candidates = [
        "/opt/homebrew/bin/agy",
        "/usr/local/bin/agy",
        "\(home)/.local/bin/agy"
    ]
    return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
}

class AntigravityService {
    private let lock = NSLock()
    private var inFlight = false

    func fetchUsage(completion: @escaping (Result<UsageData, Error>) -> Void) {
        guard let agyPath = findAgyExecutable() else {
            completion(.failure(svcError("agy CLI not found")))
            return
        }
        lock.lock()
        if inFlight { lock.unlock(); return }
        inFlight = true
        lock.unlock()

        DispatchQueue.global(qos: .utility).async { [weak self] in
            defer {
                self?.lock.lock()
                self?.inFlight = false
                self?.lock.unlock()
            }

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: agyPath)
            proc.arguments = ["usage", "--json"]
            let outPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = FileHandle.nullDevice

            do {
                try proc.run()
            } catch {
                completion(.failure(svcError("agy run err")))
                return
            }

            // 15 s timeout guard
            let killer = DispatchWorkItem {
                if proc.isRunning { proc.terminate() }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 15, execute: killer)

            let rawData = outPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            killer.cancel()

            var jsonObj = try? JSONSerialization.jsonObject(with: rawData) as? [String: Any]
            if jsonObj == nil, let str = String(data: rawData, encoding: .utf8),
               let brace = str.firstIndex(of: "{"),
               let sliced = String(str[brace...]).data(using: .utf8) {
                jsonObj = try? JSONSerialization.jsonObject(with: sliced) as? [String: Any]
            }

            guard proc.terminationStatus == 0,
                  let json = jsonObj,
                  let cmd = json["command"] as? [String: Any],
                  let payload = cmd["data"] as? [String: Any],
                  let groups = payload["groups"] as? [[String: Any]] else {
                completion(.failure(svcError("AGY no data")))
                return
            }

            // Take only the "Gemini Models" group (exclude the Claude and GPT models group)
            guard let geminiGroup = groups.first(where: {
                (($0["name"] as? String) ?? "").lowercased().contains("gemini")
            }), let buckets = geminiGroup["buckets"] as? [[String: Any]], !buckets.isEmpty else {
                completion(.failure(svcError("No Gemini group")))
                return
            }

            var fiveUsed: Double = 0
            var fiveReset: Date? = nil
            var weekUsed: Double = 0
            var weekReset: Date? = nil

            for b in buckets {
                let win = ((b["window"] as? String) ?? "").lowercased()
                let id = ((b["id"] as? String) ?? "").lowercased()
                let remFrac: Double
                if let n = b["remaining_fraction"] as? NSNumber {
                    remFrac = max(0, min(1, n.doubleValue))
                } else {
                    remFrac = 1.0
                }
                let usedPct = max(0, min(100, (1.0 - remFrac) * 100.0))
                let resetDate = (b["reset_time"] as? String).flatMap { parseISO8601Date($0) }

                if win == "5h" || id.contains("5h") {
                    fiveUsed = usedPct
                    fiveReset = resetDate
                } else if win == "weekly" || id.contains("weekly") {
                    weekUsed = usedPct
                    weekReset = resetDate
                }
            }

            completion(.success(UsageData(
                fiveHour: fiveUsed,
                fiveHourResetsAt: fiveReset,
                sevenDay: weekUsed,
                sevenDayResetsAt: weekReset,
                primaryTitle: "5-HOUR LIMIT",
                secondaryTitle: "WEEKLY LIMIT"
            )))
        }
    }
}

// MARK: - ChatGPT plan limits reported by Codex

struct CodexSnapshot {
    struct Window: Decodable {
        let used_percent: Double
        let window_minutes: Int
        let resets_at: TimeInterval?
        var reset: Date? { resets_at.map(Date.init(timeIntervalSince1970:)) }
        var remaining: Double { max(0, min(100, 100 - used_percent)) }
        var title: String {
            switch window_minutes {
            case 300: return "5 hours"
            case 10080: return "Weekly"
            case 43200: return "30 days"
            default: return "\(window_minutes) min"
            }
        }
    }

    private struct Event: Decodable {
        struct Payload: Decodable {
            struct Limits: Decodable {
                let limit_id: String?
                let primary: Window?
                let secondary: Window?
            }
            let type: String
            let rate_limits: Limits?
        }
        let timestamp: String
        let type: String
        let payload: Payload
    }

    let date: Date
    let windows: [Window]

    func displayWindows(at now: Date = Date()) -> [Window] {
        windows.compactMap { window in
            if let reset = window.reset, reset > now { return window }
            // After a 5-hour reset, Codex won't report the next countdown until it is used.
            guard window.window_minutes == 300,
                  window.reset != nil || window.used_percent == 0 else { return nil }
            return Window(used_percent: 0, window_minutes: 300, resets_at: nil)
        }
    }

    // Limit disk reads to recent tails. Decode only quota events, never message bodies.
    static func latest(in root: URL) -> CodexSnapshot? {
        let key = URLResourceKey.contentModificationDateKey
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [key],
                                                        options: [.skipsHiddenFiles]) else { return nil }
        var candidates: [(URL, Date)] = []
        for case let file as URL in files where file.pathExtension == "jsonl" {
            if let date = try? file.resourceValues(forKeys: [key]).contentModificationDate {
                candidates.append((file, date))
            }
        }
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let decoder = JSONDecoder()
        var newest: CodexSnapshot?
        for (file, modified) in candidates.sorted(by: { $0.1 > $1.1 }).prefix(10) {
            if let newest, modified < newest.date { break }
            guard let handle = try? FileHandle(forReadingFrom: file) else { continue }
            defer { try? handle.close() }
            guard let end = try? handle.seekToEnd() else { continue }
            let size = min(end, 1024 * 1024)
            do { try handle.seek(toOffset: end - size) } catch { continue }
            guard let tail = try? handle.read(upToCount: Int(size)) else { continue }
            for line in tail.split(separator: 10).reversed() {
                guard line.range(of: Data("\"rate_limits\"".utf8)) != nil,
                      let event = try? decoder.decode(Event.self, from: line),
                      event.type == "event_msg", event.payload.type == "token_count",
                      let limits = event.payload.rate_limits,
                      limits.limit_id == nil || limits.limit_id == "codex",
                      let date = format.date(from: event.timestamp) ?? ISO8601DateFormatter().date(from: event.timestamp)
                else { continue }
                if date > (newest?.date ?? .distantPast) {
                    newest = CodexSnapshot(date: date, windows: [limits.primary, limits.secondary].compactMap { $0 })
                }
                break
            }
        }
        return newest
    }
}

// MARK: - Codex sign-in (official `codex login` / `codex logout`)

enum CodexAuth {
    static func executable() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "/opt/homebrew/bin/codex",
            "/usr/local/bin/codex",
            "\(home)/.local/bin/codex",
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
            "/Applications/Codex.app/Contents/Resources/codex"
        ].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Runs codex directly (no shell) off the main thread; returns exit status and output.
    static func run(_ args: [String], timeout: TimeInterval, done: @escaping (Int32?, String) -> Void) {
        guard let path = executable() else { DispatchQueue.main.async { done(nil, "") }; return }
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: path)
            proc.arguments = args
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe
            proc.standardInput = FileHandle.nullDevice
            do { try proc.run() } catch { DispatchQueue.main.async { done(nil, "") }; return }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if proc.isRunning { proc.terminate() } }
            let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            proc.waitUntilExit()
            DispatchQueue.main.async { done(proc.terminationStatus, out) }
        }
    }

    /// nil = Codex CLI not found or status unknown.
    static func isSignedIn(_ done: @escaping (Bool?) -> Void) {
        run(["login", "status"], timeout: 10) { status, out in
            guard let status else { done(nil); return }
            done(status == 0 && out.contains("Logged in"))
        }
    }
}

// MARK: - Quota text and rings

class QuotaView: NSView {
    var showRing = false

    var progress: Double = 0  { didSet { needsDisplay = true } }
    var titleText: String = "" { didSet { needsDisplay = true } }
    var resetText: String = "" { didSet { needsDisplay = true } }
    var subText: String = ""   { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        if !showRing {
            let title: String
            switch titleText {
            case "5-HOUR LIMIT": title = "5 hours"
            case "WEEKLY LIMIT": title = "Weekly"
            case "PRO QUOTA": title = "Pro"
            case "FLASH QUOTA": title = "Flash"
            default: title = titleText
            }
            var parts = [title]
            if !subText.isEmpty {
                parts.append(String(format: "%.0f%% left", progress))
                if !resetText.isEmpty { parts.append(resetText) }
            } else if !title.isEmpty {
                parts.append("—")
            }
            centered(parts.joined(separator: "   ·   "), font: .systemFont(ofSize: 12, weight: .medium),
                     color: subText.isEmpty ? .lightGray : colorForRemaining(progress), cx: bounds.midX, y: 2)
            return
        }

        let labelH: CGFloat = 34
        let diameter = min(bounds.width, bounds.height) - labelH - 8
        let radius = diameter / 2
        let cx = bounds.midX
        let cy = labelH + (bounds.height - labelH) / 2
        let center = CGPoint(x: cx, y: cy)
        let lw: CGFloat = 8

        // Track
        ctx.saveGState()
        ctx.setStrokeColor(NSColor(white: 1, alpha: 0.07).cgColor)
        ctx.setLineWidth(lw)
        ctx.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        ctx.strokePath()
        ctx.restoreGState()

        // Progress arc
        if progress > 0 {
            let end = CGFloat(Double.pi / 2) - CGFloat(2 * Double.pi * min(progress, 100) / 100)
            let color = colorForRemaining(progress)
            ctx.saveGState()
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(lw)
            ctx.setLineCap(.round)
            ctx.addArc(center: center, radius: radius, startAngle: .pi / 2, endAngle: end, clockwise: true)
            ctx.strokePath()
            ctx.restoreGState()
        }

        // Percentage
        let pctStr = subText.isEmpty ? "—" : String(format: "%.0f%%", progress)
        centered(pctStr, font: .monospacedDigitSystemFont(ofSize: 18, weight: .semibold),
                 color: .white, cx: cx, y: cy - 10)

        if !subText.isEmpty {
            centered(subText, font: .systemFont(ofSize: 8, weight: .medium),
                     color: NSColor(white: 0.62, alpha: 1), cx: cx, y: cy - 22)
        }

        // Title
        centered(titleText, font: .systemFont(ofSize: 10, weight: .bold),
                 color: NSColor(red: 0.20, green: 0.80, blue: 1.00, alpha: 1), cx: cx, y: 20)

        // Reset
        if !resetText.isEmpty {
            centered(resetText, font: .systemFont(ofSize: 10.75, weight: .bold),
                     color: NSColor(red: 1.0, green: 0.30, blue: 0.30, alpha: 1), cx: cx, y: 4)
        }
    }

    private func centered(_ s: String, font: NSFont, color: NSColor, cx: CGFloat, y: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let sz = (s as NSString).size(withAttributes: attrs)
        (s as NSString).draw(at: CGPoint(x: cx - sz.width / 2, y: y), withAttributes: attrs)
    }
}

// MARK: - Ghost Button

class GhostButton: NSView {
    var title: String = "" { didSet { needsDisplay = true } }
    var onAction: (() -> Void)?
    private var hover = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let color = hover
            ? NSColor(red: 1.00, green: 0.65, blue: 0.35, alpha: 1)
            : NSColor(red: 0.98, green: 0.50, blue: 0.18, alpha: 1)
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10.75), .foregroundColor: color]
        let sz = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: CGPoint(x: bounds.midX - sz.width/2, y: bounds.midY - sz.height/2), withAttributes: attrs)
    }

    override func mouseEntered(with event: NSEvent) { hover = true;  needsDisplay = true }
    override func mouseExited(with event: NSEvent)  { hover = false; needsDisplay = true }
    override func mouseDown(with event: NSEvent)    { onAction?() }
}

// MARK: - Usage Panel

class UsagePanel: NSPanel {
    static let W: CGFloat = 304
    static var H: CGFloat = 200

    convenience init() {
        self.init(
            contentRect: NSRect(x: 0, y: 0, width: UsagePanel.W, height: UsagePanel.H),
            styleMask: [.nonactivatingPanel, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        level = .popUpMenu
        hasShadow = true
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .transient]

        let bg = NSView(frame: contentView!.bounds)
        bg.wantsLayer = true
        bg.layer?.backgroundColor = NSColor(red: 0.06, green: 0.055, blue: 0.13, alpha: 0.97).cgColor
        bg.layer?.cornerRadius = 14
        bg.layer?.borderWidth = 0.5
        bg.layer?.borderColor = NSColor(white: 1, alpha: 0.10).cgColor
        contentView = bg
    }
}

// MARK: - Login Window

class PopupNavDelegate: NSObject, WKNavigationDelegate {
    var popupWindow: NSWindow?

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(authNavigationPolicy(navigationAction))
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if isTrustedHost(webView.url, expected: "claude.ai") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.popupWindow?.close() }
        }
    }
}

class LoginWindowController: NSObject, WKNavigationDelegate, WKUIDelegate {
    var window: NSWindow!
    var webView: WKWebView!
    var onSuccess: (() -> Void)?
    private let popupNav = PopupNavDelegate()
    private var done = false

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(authNavigationPolicy(navigationAction))
    }

    func closeAll() {
        popupNav.popupWindow?.orderOut(nil)
        popupNav.popupWindow?.close()
        popupNav.popupWindow = nil
        window?.orderOut(nil)
        window?.close()
    }

    func show() {
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 620),
            styleMask: [.titled, .closable], backing: .buffered, defer: false
        )
        w.title = "Sign in to Claude"
        w.center()
        w.isReleasedWhenClosed = false

        let cfg = WKWebViewConfiguration()
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 480, height: 620), configuration: cfg)
        wv.navigationDelegate = self
        wv.uiDelegate = self
        w.contentView = wv
        self.webView = wv; self.window = w

        // Clear only claude.ai cookies — the Gemini Google session is kept
        let store = WKWebsiteDataStore.default()
        store.fetchDataRecords(ofTypes: [WKWebsiteDataTypeCookies]) { [weak self] records in
            let claudeRecords = records.filter { $0.displayName.lowercased().contains("claude") }
            store.removeData(ofTypes: [WKWebsiteDataTypeCookies], for: claudeRecords) {
                DispatchQueue.main.async {
                    self?.webView.load(URLRequest(url: URL(string: "\(CLAUDE_BASE)/login")!))
                    w.makeKeyAndOrderFront(nil)
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
    }

    func webView(_ webView: WKWebView, createWebViewWith cfg: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard isAllowedAuthURL(action.request.url) else { return nil }
        let pv = WKWebView(frame: NSRect(x: 0, y: 0, width: 480, height: 620), configuration: cfg)
        pv.navigationDelegate = popupNav; pv.uiDelegate = self
        let pw = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 620),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        pw.title = "Sign in"; pw.isReleasedWhenClosed = false
        pw.contentView = pv; pw.center(); pw.makeKeyAndOrderFront(nil)
        popupNav.popupWindow = pw
        return pv
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !done, let urlObj = webView.url else { return }
        let url = urlObj.absoluteString
        if isTrustedHost(urlObj, expected: "claude.ai") && !url.contains("/login") && !url.contains("/auth") {
            done = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.onSuccess?() }
        }
    }
}

class GeminiLoginWindowController: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    var window: NSWindow!
    var webView: WKWebView!
    var onSuccess: (() -> Void)?
    var onClose: (() -> Void)?
    private let popupNav = PopupNavDelegate()
    private var done = false
    private var sawAuthFlow = false

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(authNavigationPolicy(navigationAction))
    }

    func closeAll() {
        popupNav.popupWindow?.orderOut(nil)
        popupNav.popupWindow?.close()
        popupNav.popupWindow = nil
        window?.delegate = nil
        window?.orderOut(nil)
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        if !done {
            onClose?()
        }
    }

    func show() {
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 640),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false
        )
        w.title = "Sign in to Gemini"
        w.center()
        w.isReleasedWhenClosed = false
        w.delegate = self

        let cfg = WKWebViewConfiguration()
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 480, height: 640), configuration: cfg)
        wv.navigationDelegate = self
        wv.uiDelegate = self
        w.contentView = wv
        self.webView = wv; self.window = w

        // Open the Google account chooser / sign-in screen directly; returns to gemini.google.com/usage after sign-in
        let loginURL = URL(string: "https://accounts.google.com/AccountChooser?continue=https%3A%2F%2Fgemini.google.com%2Fusage")!
        wv.load(URLRequest(url: loginURL))
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func webView(_ webView: WKWebView, createWebViewWith cfg: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard isAllowedAuthURL(action.request.url) else { return nil }
        let pv = WKWebView(frame: NSRect(x: 0, y: 0, width: 480, height: 640), configuration: cfg)
        pv.navigationDelegate = popupNav; pv.uiDelegate = self
        let pw = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 640),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        pw.title = "Sign in"; pw.isReleasedWhenClosed = false
        pw.contentView = pv; pw.center(); pw.makeKeyAndOrderFront(nil)
        popupNav.popupWindow = pw
        return pv
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !done, let urlObj = webView.url else { return }
        let url = urlObj.absoluteString
        if isTrustedHost(urlObj, expected: "accounts.google.com") || url.contains("/signin") || url.contains("ServiceLogin") || url.contains("AccountChooser") {
            sawAuthFlow = true
            return
        }
        if sawAuthFlow && isTrustedHost(urlObj, expected: "gemini.google.com") {
            hasGoogleAuthCookie(in: webView.configuration.websiteDataStore) { [weak self] hasCookie in
                guard let self, !self.done, hasCookie else { return }
                self.done = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in self?.onSuccess?() }
            }
        }
    }
}

// MARK: - Settings

let kShowRings = "showQuotaRings"
let kRefreshInterval  = "refreshInterval"
let kShowClaudeResets = "showClaudeResets"
let kChatGPTEnabled = "chatGPTEnabled"

func savedChatGPTEnabled() -> Bool {
    UserDefaults.standard.object(forKey: kChatGPTEnabled) as? Bool ?? true
}

let kGeminiEnabled    = "geminiEnabled"
let kGeminiSource     = "geminiSourceV2"

func savedShowClaudeResets() -> Bool {
    if UserDefaults.standard.object(forKey: kShowClaudeResets) == nil { return true }
    return UserDefaults.standard.bool(forKey: kShowClaudeResets)
}

func savedGeminiEnabled() -> Bool {
    if UserDefaults.standard.object(forKey: kGeminiEnabled) == nil { return true }
    return UserDefaults.standard.bool(forKey: kGeminiEnabled)
}

func savedGeminiSource() -> GeminiSource {
    if let raw = UserDefaults.standard.string(forKey: kGeminiSource),
       let src = GeminiSource(rawValue: raw) {
        return src
    }
    // Auto-select Antigravity if `agy` CLI is installed, otherwise fall back to Gemini Web
    return findAgyExecutable() != nil ? .antigravity : .web
}

func savedInterval() -> TimeInterval {
    // Undocumented endpoints: poll gently (default 60 s, minimum 30 s)
    let v = UserDefaults.standard.double(forKey: kRefreshInterval)
    return v > 0 ? max(30, v) : 60
}

// Menu bar color ranges (remaining %): green ≥ green, yellow ≥ yellow, orange ≥ orange, below that red
struct ColorBounds { var green: Double; var yellow: Double; var orange: Double }

func savedColorBounds() -> ColorBounds {
    let d = UserDefaults.standard
    func get(_ k: String, _ def: Double) -> Double { d.object(forKey: k) == nil ? def : d.double(forKey: k) }
    return ColorBounds(green: get("colorGreen", 70), yellow: get("colorYellow", 45), orange: get("colorOrange", 10))
}

// MARK: - AI Model Vector Logos

enum AILogo {
    static let chatGPT = NSImage(named: "ChatGPT")

    /// Authentic Claude 12-ray organic starburst in warm terracotta/coral (#D97757)
    static func drawClaude(in rect: NSRect, alpha: CGFloat = 1.0) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        let cx = rect.midX, cy = rect.midY
        let r = min(rect.width, rect.height) * 0.48
        let color = NSColor(red: 0.851, green: 0.467, blue: 0.341, alpha: alpha)

        // Subtle angular offsets and alternating ray lengths matching the official Claude spark mark
        let rayCount = 12
        let coreR = r * 0.24
        ctx.setFillColor(color.cgColor)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineCap(.round)

        // Central hub
        ctx.fillEllipse(in: CGRect(x: cx - coreR, y: cy - coreR, width: coreR * 2, height: coreR * 2))

        // 12 crisp tapered rays radiating from hub
        let angleJitter: [CGFloat] = [0.0, 0.04, -0.03, 0.02, -0.04, 0.03, 0.0, -0.03, 0.04, -0.02, 0.03, -0.04]
        let lengthScale: [CGFloat] = [1.00, 0.84, 0.96, 0.82, 1.00, 0.86, 0.98, 0.82, 0.96, 0.85, 1.00, 0.84]
        for i in 0..<rayCount {
            let baseAngle = (CGFloat(i) / CGFloat(rayCount)) * .pi * 2.0 + .pi * 0.06
            let a = baseAngle + angleJitter[i]
            let tipR = r * lengthScale[i]
            let innerR = coreR * 0.72
            let halfInner = r * 0.055
            let halfOuter = r * 0.088
            let dx = cos(a), dy = sin(a)
            let nx = -dy, ny = dx

            let path = CGMutablePath()
            path.move(to: CGPoint(x: cx + dx * innerR + nx * halfInner, y: cy + dy * innerR + ny * halfInner))
            path.addLine(to: CGPoint(x: cx + dx * (tipR - halfOuter) + nx * halfOuter, y: cy + dy * (tipR - halfOuter) + ny * halfOuter))
            path.addQuadCurve(
                to: CGPoint(x: cx + dx * (tipR - halfOuter) - nx * halfOuter, y: cy + dy * (tipR - halfOuter) - ny * halfOuter),
                control: CGPoint(x: cx + dx * (tipR + halfOuter * 0.55), y: cy + dy * (tipR + halfOuter * 0.55))
            )
            path.addLine(to: CGPoint(x: cx + dx * innerR - nx * halfInner, y: cy + dy * innerR - ny * halfInner))
            path.closeSubpath()
            ctx.addPath(path)
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    /// Official Google Gemini 4-pointed concave astroid star with blue-cyan-violet gradient
    static func drawGemini(in rect: NSRect, alpha: CGFloat = 1.0) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        let cx = rect.midX, cy = rect.midY
        let r = min(rect.width, rect.height) * 0.50
        let c = r * 0.31

        let path = CGMutablePath()
        path.move(to: CGPoint(x: cx, y: cy + r))
        path.addCurve(to: CGPoint(x: cx + r, y: cy), control1: CGPoint(x: cx, y: cy + c), control2: CGPoint(x: cx + c, y: cy))
        path.addCurve(to: CGPoint(x: cx, y: cy - r), control1: CGPoint(x: cx + c, y: cy), control2: CGPoint(x: cx, y: cy - c))
        path.addCurve(to: CGPoint(x: cx - r, y: cy), control1: CGPoint(x: cx, y: cy - c), control2: CGPoint(x: cx - c, y: cy))
        path.addCurve(to: CGPoint(x: cx, y: cy + r), control1: CGPoint(x: cx - c, y: cy), control2: CGPoint(x: cx, y: cy + c))
        path.closeSubpath()

        ctx.addPath(path)
        ctx.clip()

        let cs = CGColorSpaceCreateDeviceRGB()
        let colors = [
            NSColor(red: 0.62, green: 0.42, blue: 0.90, alpha: alpha).cgColor, // Gemini violet
            NSColor(red: 0.26, green: 0.52, blue: 0.96, alpha: alpha).cgColor, // Gemini blue
            NSColor(red: 0.14, green: 0.80, blue: 0.98, alpha: alpha).cgColor  // Gemini sky cyan
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0.0, 0.50, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: rect.minX, y: rect.minY),
                end: CGPoint(x: rect.maxX, y: rect.maxY),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        ctx.restoreGState()
    }

    static func image(for provider: String, size: CGFloat, alpha: CGFloat = 1.0) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            if provider == "claude" {
                drawClaude(in: rect, alpha: alpha)
            } else {
                drawGemini(in: rect, alpha: alpha)
            }
            return true
        }
        img.isTemplate = false
        return img
    }
}

func colorForRemaining(_ r: Double) -> NSColor {
    let b = savedColorBounds()
    if r >= b.green  { return NSColor(red: 0.22, green: 1.0, blue: 0.08, alpha: 1) }  // neon green
    if r >= b.yellow { return .systemYellow }
    if r >= b.orange { return .systemOrange }
    return .systemRed
}

class SettingsWindowController: NSObject, NSWindowDelegate {
    var window: NSWindow?
    var onSave: ((TimeInterval) -> Void)?
    var onClose: (() -> Void)?
    var onSignOutClaude: (() -> Void)?
    var onGeminiAuth: (() -> Void)?

    private var intervalField: NSTextField?
    private var boundFields: [NSTextField] = []
    private var showClaudeResetsCheckbox: NSButton?
    private var ringsCheckbox: NSButton?
    private var chatGPTCheckbox: NSButton?
    private var chatGPTAuthBtn: NSButton?
    private var chatGPTSignedIn: Bool?
    private var geminiEnabledCheckbox: NSButton?
    private var geminiSourcePopup: NSPopUpButton?

    func windowWillClose(_ notification: Notification) {
        cleanupFields()
        onClose?()
    }

    private func cleanupFields() {
        window?.delegate = nil
        window = nil
        intervalField = nil; boundFields = []
        ringsCheckbox = nil; chatGPTCheckbox = nil; chatGPTAuthBtn = nil
        showClaudeResetsCheckbox = nil
        geminiEnabledCheckbox = nil; geminiSourcePopup = nil
    }

    func show(currentInterval: TimeInterval, geminiLoggedIn: Bool) {
        if let w = window { w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); return }

        let W: CGFloat = 360, H: CGFloat = 322
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: W, height: H),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Usage Settings"
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()

        let root = w.contentView!

        // ── General | Claude | Gemini | ChatGPT ──
        let tabView = NSTabView(frame: NSRect(x: 12, y: 48, width: W - 24, height: H - 58))
        root.addSubview(tabView)

        let innerW = tabView.contentRect.width > 0 ? tabView.contentRect.width : (W - 44)
        let innerH = tabView.contentRect.height > 0 ? tabView.contentRect.height : (H - 96)

        // ══════════════════════════════════════════════
        // TAB 1: GENERAL (shared settings)
        // ══════════════════════════════════════════════
        let generalTab = NSTabViewItem(identifier: "general")
        generalTab.label = "General"
        let gv = NSView(frame: NSRect(x: 0, y: 0, width: innerW, height: innerH))
        generalTab.view = gv
        var gy = innerH

        gy -= 24
        let t1 = NSTextField(labelWithString: "Refresh Interval")
        t1.font = .systemFont(ofSize: 12, weight: .medium)
        t1.frame = NSRect(x: 14, y: gy, width: 140, height: 18)
        gv.addSubview(t1)

        let field = NSTextField(frame: NSRect(x: 160, y: gy - 3, width: 64, height: 24))
        field.stringValue = String(Int(currentInterval))
        field.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        field.alignment = .center; field.bezelStyle = .roundedBezel
        gv.addSubview(field)
        intervalField = field

        let unit = NSTextField(labelWithString: "seconds")
        unit.font = .systemFont(ofSize: 11); unit.textColor = .secondaryLabelColor
        unit.frame = NSRect(x: 230, y: gy - 1, width: 64, height: 18)
        gv.addSubview(unit)

        gy -= 30
        let rings = NSButton(checkboxWithTitle: "Show quotas as rings instead of text", target: nil, action: nil)
        rings.state = UserDefaults.standard.bool(forKey: kShowRings) ? .on : .off
        rings.frame = NSRect(x: 14, y: gy, width: innerW - 28, height: 20)
        gv.addSubview(rings)
        ringsCheckbox = rings

        gy -= 16
        let sep1 = NSBox(frame: NSRect(x: 14, y: gy, width: innerW - 28, height: 1))
        sep1.boxType = .separator
        gv.addSubview(sep1)

        gy -= 22
        let t2 = NSTextField(labelWithString: "Color Thresholds (Remaining %)")
        t2.font = .systemFont(ofSize: 12, weight: .medium)
        t2.frame = NSRect(x: 14, y: gy, width: innerW - 28, height: 18)
        gv.addSubview(t2)

        let cb = savedColorBounds()
        let rows: [(String, NSColor, Double?)] = [
            ("Green  from", NSColor(red: 0.22, green: 1.0, blue: 0.08, alpha: 1), cb.green),
            ("Yellow from", .systemYellow, cb.yellow),
            ("Orange from", .systemOrange, cb.orange),
            ("Red below orange", .systemRed, nil)
        ]
        boundFields = []
        for (title, color, val) in rows {
            gy -= 24
            let dot = NSView(frame: NSRect(x: 14, y: gy + 6, width: 10, height: 10))
            dot.wantsLayer = true
            dot.layer?.backgroundColor = color.cgColor
            dot.layer?.cornerRadius = 5
            gv.addSubview(dot)
            let l = NSTextField(labelWithString: title)
            l.font = .systemFont(ofSize: 11)
            l.frame = NSRect(x: 32, y: gy + 2, width: 120, height: 16)
            gv.addSubview(l)
            if let val {
                let tf = NSTextField(frame: NSRect(x: 156, y: gy, width: 52, height: 22))
                tf.stringValue = String(Int(val))
                tf.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
                tf.alignment = .center; tf.bezelStyle = .roundedBezel
                gv.addSubview(tf)
                boundFields.append(tf)
                let pct = NSTextField(labelWithString: "% and above")
                pct.font = .systemFont(ofSize: 11); pct.textColor = .secondaryLabelColor
                pct.frame = NSRect(x: 214, y: gy + 2, width: 92, height: 16)
                gv.addSubview(pct)
            }
        }

        tabView.addTabViewItem(generalTab)

        // ══════════════════════════════════════════════
        // TAB 2: CLAUDE (Claude-specific settings)
        // ══════════════════════════════════════════════
        let claudeTab = NSTabViewItem(identifier: "claude")
        claudeTab.label = "Claude"
        let cv = NSView(frame: NSRect(x: 0, y: 0, width: innerW, height: innerH))
        claudeTab.view = cv
        var cy = innerH

        cy -= 26
        let cDispTitle = NSTextField(labelWithString: "Display")
        cDispTitle.font = .systemFont(ofSize: 12, weight: .medium)
        cDispTitle.frame = NSRect(x: 14, y: cy, width: innerW - 28, height: 18)
        cv.addSubview(cDispTitle)

        cy -= 24
        let crCb = NSButton(checkboxWithTitle: "Show Limit Resets section in popup", target: nil, action: nil)
        crCb.font = .systemFont(ofSize: 11)
        crCb.state = savedShowClaudeResets() ? .on : .off
        crCb.frame = NSRect(x: 14, y: cy, width: innerW - 28, height: 18)
        cv.addSubview(crCb)
        showClaudeResetsCheckbox = crCb

        cy -= 20
        let cSep = NSBox(frame: NSRect(x: 14, y: cy, width: innerW - 28, height: 1))
        cSep.boxType = .separator
        cv.addSubview(cSep)

        cy -= 24
        let cAccTitle = NSTextField(labelWithString: "Account")
        cAccTitle.font = .systemFont(ofSize: 12, weight: .medium)
        cAccTitle.frame = NSRect(x: 14, y: cy, width: innerW - 28, height: 18)
        cv.addSubview(cAccTitle)

        cy -= 34
        let cSignOutBtn = NSButton(frame: NSRect(x: 14, y: cy, width: 130, height: 26))
        cSignOutBtn.title = "Sign out Claude"
        cSignOutBtn.bezelStyle = .rounded
        cSignOutBtn.target = self; cSignOutBtn.action = #selector(signOutClaudeTapped)
        cv.addSubview(cSignOutBtn)

        tabView.addTabViewItem(claudeTab)

        // ══════════════════════════════════════════════
        // TAB 3: GEMINI (Gemini-specific settings)
        // ══════════════════════════════════════════════
        let geminiTab = NSTabViewItem(identifier: "gemini")
        geminiTab.label = "Gemini"
        let mv = NSView(frame: NSRect(x: 0, y: 0, width: innerW, height: innerH))
        geminiTab.view = mv
        var my = innerH

        my -= 26
        let gDispTitle = NSTextField(labelWithString: "Monitoring")
        gDispTitle.font = .systemFont(ofSize: 12, weight: .medium)
        gDispTitle.frame = NSRect(x: 14, y: my, width: innerW - 28, height: 18)
        mv.addSubview(gDispTitle)

        my -= 24
        let gcb = NSButton(checkboxWithTitle: "Show Gemini in menu bar & popup", target: nil, action: nil)
        gcb.font = .systemFont(ofSize: 11)
        gcb.state = savedGeminiEnabled() ? .on : .off
        gcb.frame = NSRect(x: 14, y: my, width: innerW - 28, height: 18)
        mv.addSubview(gcb)
        geminiEnabledCheckbox = gcb

        my -= 30
        let srcLbl = NSTextField(labelWithString: "Source")
        srcLbl.font = .systemFont(ofSize: 11)
        srcLbl.frame = NSRect(x: 14, y: my + 3, width: 52, height: 18)
        mv.addSubview(srcLbl)

        let popup = NSPopUpButton(frame: NSRect(x: 70, y: my, width: innerW - 84, height: 24), pullsDown: false)
        popup.addItems(withTitles: [
            "Antigravity (agy CLI)",
            "Gemini Web (gemini.google.com)",
            "Gemini CLI (~/.gemini)"
        ])
        switch savedGeminiSource() {
        case .antigravity: popup.selectItem(at: 0)
        case .web:         popup.selectItem(at: 1)
        case .cli:         popup.selectItem(at: 2)
        }
        popup.font = .systemFont(ofSize: 11)
        mv.addSubview(popup)
        geminiSourcePopup = popup

        my -= 18
        let gSep = NSBox(frame: NSRect(x: 14, y: my, width: innerW - 28, height: 1))
        gSep.boxType = .separator
        mv.addSubview(gSep)

        my -= 24
        let gAccTitle = NSTextField(labelWithString: "Account (Web)")
        gAccTitle.font = .systemFont(ofSize: 12, weight: .medium)
        gAccTitle.frame = NSRect(x: 14, y: my, width: innerW - 28, height: 18)
        mv.addSubview(gAccTitle)

        my -= 34
        let gAuthBtn = NSButton(frame: NSRect(x: 14, y: my, width: 130, height: 26))
        gAuthBtn.title = geminiLoggedIn ? "Sign out Gemini" : "Sign in to Gemini"
        gAuthBtn.bezelStyle = .rounded
        gAuthBtn.target = self; gAuthBtn.action = #selector(geminiAuthTapped)
        mv.addSubview(gAuthBtn)

        tabView.addTabViewItem(geminiTab)

        let chatTab = NSTabViewItem(identifier: "chatGPT")
        chatTab.label = "ChatGPT"
        let chatView = NSView(frame: mv.frame)
        chatTab.view = chatView
        let check = NSButton(checkboxWithTitle: "Show ChatGPT in menu bar & popup", target: nil, action: nil)
        check.font = .systemFont(ofSize: 11)
        check.state = savedChatGPTEnabled() ? .on : .off
        check.frame = NSRect(x: 14, y: innerH - 34, width: innerW - 28, height: 20)
        chatView.addSubview(check)
        chatGPTCheckbox = check
        let hint = NSTextField(wrappingLabelWithString: "Shows Codex limits for your ChatGPT plan from local Codex sessions. Use Codex to update the numbers. ChatGPT chat messages are counted separately.")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.frame = NSRect(x: 16, y: innerH - 110, width: innerW - 32, height: 64)
        chatView.addSubview(hint)

        let chSep = NSBox(frame: NSRect(x: 14, y: innerH - 122, width: innerW - 28, height: 1))
        chSep.boxType = .separator
        chatView.addSubview(chSep)

        let chAccTitle = NSTextField(labelWithString: "Account (Codex)")
        chAccTitle.font = .systemFont(ofSize: 12, weight: .medium)
        chAccTitle.frame = NSRect(x: 14, y: innerH - 146, width: innerW - 28, height: 18)
        chatView.addSubview(chAccTitle)

        let chBtn = NSButton(frame: NSRect(x: 14, y: innerH - 180, width: 150, height: 26))
        chBtn.bezelStyle = .rounded
        chBtn.target = self; chBtn.action = #selector(chatGPTAuthTapped)
        chatView.addSubview(chBtn)
        chatGPTAuthBtn = chBtn
        refreshChatGPTAuthButton()
        tabView.addTabViewItem(chatTab)

        // ── Save button ──
        let saveBtn = NSButton(frame: NSRect(x: W - 90, y: 12, width: 76, height: 28))
        saveBtn.title = "Save"; saveBtn.bezelStyle = .rounded; saveBtn.keyEquivalent = "\r"
        saveBtn.target = self; saveBtn.action = #selector(save)
        root.addSubview(saveBtn)

        self.window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    @objc private func signOutClaudeTapped() {
        let cb = onSignOutClaude
        window?.close()
        cb?()
    }

    private func refreshChatGPTAuthButton() {
        guard let btn = chatGPTAuthBtn else { return }
        btn.title = "Checking…"; btn.isEnabled = false
        CodexAuth.isSignedIn { [weak self] signedIn in
            guard let self, let btn = self.chatGPTAuthBtn else { return }
            self.chatGPTSignedIn = signedIn
            switch signedIn {
            case .some(true):  btn.title = "Sign out ChatGPT"; btn.isEnabled = true
            case .some(false): btn.title = "Sign in to ChatGPT"; btn.isEnabled = true
            case .none:        btn.title = "Codex not found"; btn.isEnabled = false
            }
        }
    }

    @objc private func chatGPTAuthTapped() {
        guard let btn = chatGPTAuthBtn, let signedIn = chatGPTSignedIn else { return }
        if signedIn {
            let alert = NSAlert()
            alert.messageText = "Sign out of ChatGPT in Codex?"
            alert.informativeText = "This runs `codex logout`, which signs Codex out on this Mac, including Codex in the ChatGPT app."
            alert.addButton(withTitle: "Sign Out")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            btn.title = "Signing out…"; btn.isEnabled = false
            CodexAuth.run(["logout"], timeout: 20) { [weak self] _, _ in self?.refreshChatGPTAuthButton() }
        } else {
            // `codex login` opens the ChatGPT sign-in page in the default browser and waits for it.
            btn.title = "Finish in browser…"; btn.isEnabled = false
            CodexAuth.run(["login"], timeout: 300) { [weak self] _, _ in self?.refreshChatGPTAuthButton() }
        }
    }

    @objc private func geminiAuthTapped() {
        let cb = onGeminiAuth
        window?.close()
        cb?()
    }

    @objc func save() {
        let secs = max(30, TimeInterval(intervalField?.integerValue ?? 60))
        // adjust so that green > yellow > orange
        let vals = boundFields.map { Double($0.integerValue) }
        let o = max(1.0, min(97.0, vals.count > 2 ? vals[2] : 10))
        let yl = max(o + 1, min(98.0, vals.count > 1 ? vals[1] : 45))
        let g = max(yl + 1, min(99.0, vals.count > 0 ? vals[0] : 70))
        UserDefaults.standard.set(secs,                                   forKey: kRefreshInterval)
        UserDefaults.standard.set(g,  forKey: "colorGreen")
        UserDefaults.standard.set(yl, forKey: "colorYellow")
        UserDefaults.standard.set(o,  forKey: "colorOrange")
        UserDefaults.standard.set(showClaudeResetsCheckbox?.state == .on, forKey: kShowClaudeResets)
        UserDefaults.standard.set(ringsCheckbox?.state == .on, forKey: kShowRings)
        UserDefaults.standard.set(chatGPTCheckbox?.state == .on, forKey: kChatGPTEnabled)
        UserDefaults.standard.set(geminiEnabledCheckbox?.state == .on,    forKey: kGeminiEnabled)
        let selectedSrc: GeminiSource
        switch geminiSourcePopup?.indexOfSelectedItem ?? 0 {
        case 1:  selectedSrc = .web
        case 2:  selectedSrc = .cli
        default: selectedSrc = .antigravity
        }
        UserDefaults.standard.set(selectedSrc.rawValue,                   forKey: kGeminiSource)
        onSave?(secs)

        window?.close()
        cleanupFields()
    }
}

// MARK: - App Delegate

class AppDelegate: NSObject, NSApplicationDelegate {
    var showRings = UserDefaults.standard.bool(forKey: kShowRings)
    var chatEnabled = savedChatGPTEnabled()
    var chatTimer: Timer?
    var chatSnapshot: CodexSnapshot?
    var chatLoading = false
    var chatRows: [QuotaView] = []
    var chatDate: NSTextField?
    var chatLimits: [CodexSnapshot.Window] {
        chatSnapshot?.displayWindows() ?? []
    }

    func startChatPolling() {
        chatTimer?.invalidate()
        guard chatEnabled else {
            chatSnapshot = nil
            renderStatusIcon()
            return
        }
        fetchChatUsage()
        chatTimer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            self?.fetchChatUsage()
        }
    }

    func fetchChatUsage() {
        guard chatEnabled, !chatLoading else { return }
        chatLoading = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let home = ProcessInfo.processInfo.environment["CODEX_HOME"] ?? NSHomeDirectory() + "/.codex"
            let snapshot = CodexSnapshot.latest(in: URL(fileURLWithPath: home).appendingPathComponent("sessions"))
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.chatLoading = false
                guard self.chatEnabled else { return }
                self.chatSnapshot = snapshot
                self.updateChatPanel()
                self.renderStatusIcon()
            }
        }
    }

    func updateChatPanel() {
        let limits = chatLimits
        let fmt = displayDateFormatter("dd MMM HH:mm")
        chatDate?.stringValue = chatSnapshot.map { fmt.string(from: $0.date) } ?? ""
        if limits.isEmpty { chatDate?.stringValue = "Use Codex to refresh" }
        for (index, row) in chatRows.enumerated() {
            row.isHidden = index > 0 && index >= limits.count
            if showRings && index == 0 {
                row.setFrameOrigin(NSPoint(x: limits.count < 2 ? (UsagePanel.W - row.frame.width) / 2 : 10, y: row.frame.minY))
            }
            if index < limits.count {
                let limit = limits[index]
                row.titleText = showRings ? limit.title.uppercased() : limit.title
                row.progress = limit.remaining
                row.subText = String(format: "%.0f%% used", limit.used_percent)
                row.resetText = formattedResetCountdown(limit.reset)
            } else {
                row.titleText = "No quota data"
                row.progress = 0
                row.subText = ""
                row.resetText = ""
            }
        }
    }

    var statusItem: NSStatusItem!
    var panel: UsagePanel?
    var loginWC: LoginWindowController?
    var settingsWC: SettingsWindowController?
    let svc = ClaudeService()
    var timer: Timer?
    var refreshInterval: TimeInterval = savedInterval()
    var lastUsage: UsageData?
    var resets: [LimitReset] = []
    var hourglassTimer: Timer?
    var eventMonitor: Any?
    var showClaudeResets: Bool = savedShowClaudeResets()

    var fiveHourRing: QuotaView!
    var sevenDayRing: QuotaView!
    var timeLabel: NSTextField!

    // Gemini service and panel components (inside the shared menu bar item and shared panel)
    var geminiLoginWC: GeminiLoginWindowController?
    let antigravitySvc = AntigravityService()
    let geminiWebSvc = GeminiWebService()
    let geminiCLISvc = GeminiCLIService()
    var geminiTimer: Timer?
    var geminiEnabled: Bool = savedGeminiEnabled()
    var geminiSource: GeminiSource = savedGeminiSource()
    var lastGeminiUsage: UsageData?
    var geminiLastError: String?
    var geminiPrimaryRing: QuotaView?
    var geminiSecondaryRing: QuotaView?
    var geminiTimeLabel: NSTextField?
    var geminiSourceBadge: NSTextField?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupStatusBar()
        startChatPolling()
        setupGeminiIfNeeded()
        checkSession()
        observeSleep()
    }

    // Stop polling while the Mac sleeps; resume the timers that were running after wake
    private var claudeWasPolling = false
    private var geminiWasPolling = false

    func observeSleep() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.chatTimer?.invalidate()
            self.claudeWasPolling = self.timer != nil
            self.geminiWasPolling = self.geminiTimer != nil
            self.timer?.invalidate(); self.timer = nil
            self.geminiTimer?.invalidate(); self.geminiTimer = nil
        }
        nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            // Give the network a moment to come back
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                guard let self else { return }
                self.startChatPolling()
                if self.claudeWasPolling { self.startPolling() }
                if self.geminiWasPolling { self.startGeminiPolling() }
            }
        }
    }

    // MARK: Session check

    func checkSession() {
        svc.loadHome { [weak self] loggedIn in
            DispatchQueue.main.async {
                if loggedIn {
                    self?.afterLogin()
                } else {
                    self?.showLoginWindow()
                }
            }
        }
    }

    func afterLogin() {
        svc.fetchOrgId { [weak self] id, signedOut in
            DispatchQueue.main.async {
                guard let self else { return }
                self.svc.orgId = id
                if id != nil {
                    self.startPolling()
                } else if signedOut {
                    // The answer had no organization. Opening the sign-in window clears the claude.ai cookies,
                    // so first confirm the session really ended (claude.ai redirects to /login); an error answer
                    // such as a rate limit must not sign the user out.
                    self.svc.loadHome { [weak self] loggedIn in
                        DispatchQueue.main.async {
                            guard let self else { return }
                            if loggedIn {
                                self.retryOrgLater(status: "Retrying")
                            } else {
                                self.timer?.invalidate(); self.timer = nil
                                self.timeLabel?.stringValue = "Sign in"
                                self.showLoginWindow()
                            }
                        }
                    }
                } else {
                    self.retryOrgLater(status: "Offline")
                }
            }
        }
    }

    // Retry on the normal interval (never immediately, to avoid a request loop)
    private func retryOrgLater(status: String) {
        timeLabel?.stringValue = status
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
                self?.fetchUsage()
            }
        }
    }

    // MARK: Status Bar

    func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        renderStatusIcon(nil)
        statusItem.button?.action = #selector(handleClick)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem.button?.target = self
    }

    func startHourglassTimer() {
        hourglassTimer?.invalidate()
        hourglassTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.chatEnabled { self.updateChatPanel() }
            if let u = self.lastUsage {
                self.fiveHourRing?.resetText = self.formattedResetCountdown(u.fiveHourResetsAt)
                self.sevenDayRing?.resetText = self.formattedResetCountdown(u.sevenDayResetsAt)
            }
            if self.geminiEnabled, let g = self.lastGeminiUsage {
                self.geminiPrimaryRing?.resetText = self.formattedResetCountdown(g.fiveHourResetsAt)
                self.geminiSecondaryRing?.resetText = self.formattedResetCountdown(g.sevenDayResetsAt)
            }
        }
    }

    func resetCountdown(resetsAt: Date?) -> String {
        guard let resetsAt else { return "" }
        let secs = max(0, resetsAt.timeIntervalSinceNow)
        if secs < 60 { return "<1m" }
        let totalMins = Int(secs) / 60
        let d = totalMins / (24 * 60)
        let h = (totalMins % (24 * 60)) / 60
        let m = totalMins % 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }

    func formattedResetCountdown(_ resetsAt: Date?) -> String {
        let cd = resetCountdown(resetsAt: resetsAt)
        return cd.isEmpty ? "" : "↺ \(cd)"
    }

    func renderStatusIcon(_ usage: Double? = nil) {
        guard let btn = statusItem.button else { return }
        let claudeUsage = usage ?? lastUsage?.fiveHour
        let cRem = claudeUsage.map { max(0, min(100, 100 - $0)) }
        let cTint: NSColor? = cRem.map { colorForRemaining($0) }
        let cVal = cRem.map { String(format: "%.0f%%", $0) } ?? "–%"

        let showChat = chatEnabled
        let remaining = chatLimits.first?.remaining
        let chatValue = remaining.map { String(format: "%.0f%%", $0) } ?? "–%"
        let chatTint = remaining.map(colorForRemaining) ?? NSColor.labelColor
        let showGemini = geminiEnabled
        let gRem = showGemini ? lastGeminiUsage.map { max(0, min(100, 100 - $0.fiveHour)) } : nil
        let gTint: NSColor? = gRem.map { colorForRemaining($0) }
        let gVal = gRem.map { String(format: "%.0f%%", $0) } ?? "–%"

        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        let cSize = (cVal as NSString).size(withAttributes: [.font: font])
        let gSize = showGemini ? (gVal as NSString).size(withAttributes: [.font: font]) : .zero

        let claudeIconSize: CGFloat = 21.2
        let geminiIconSize: CGFloat = 23.6
        let iconGap: CGFloat = 3.5
        let groupGap: CGFloat = 9.0
        let padX: CGFloat = 2.0
        let barH: CGFloat = 24.0

        var totalW = padX + claudeIconSize + iconGap + ceil(cSize.width) + padX
        if showGemini {
            totalW += groupGap + geminiIconSize + iconGap + ceil(gSize.width)
        }

        if showChat {
            totalW += groupGap + 19 + iconGap + ceil((chatValue as NSString).size(withAttributes: [.font: font]).width)
        }
        let img = NSImage(size: NSSize(width: totalW, height: barH), flipped: false) { _ in
            var x = padX
            let cIconY = (barH - claudeIconSize) / 2.0

            // Claude vector logo + remaining %
            AILogo.drawClaude(in: NSRect(x: x, y: cIconY, width: claudeIconSize, height: claudeIconSize),
                              alpha: cRem == nil ? 0.50 : 1.0)
            x += claudeIconSize + iconGap

            let cTextY = (barH - cSize.height) / 2.0 + 0.5
            (cVal as NSString).draw(at: NSPoint(x: x, y: cTextY), withAttributes: [
                .font: font,
                .foregroundColor: cTint ?? NSColor.labelColor
            ])
            x += ceil(cSize.width)

            if showGemini {
                x += groupGap
                let gIconY = (barH - geminiIconSize) / 2.0
                // Gemini vector logo (+20% for balanced optical weight) + remaining %
                AILogo.drawGemini(in: NSRect(x: x, y: gIconY, width: geminiIconSize, height: geminiIconSize),
                                  alpha: gRem == nil ? 0.50 : 1.0)
                x += geminiIconSize + iconGap

                let gTextY = (barH - gSize.height) / 2.0 + 0.5
                (gVal as NSString).draw(at: NSPoint(x: x, y: gTextY), withAttributes: [
                    .font: font,
                    .foregroundColor: gTint ?? NSColor.labelColor
                ])
                x += ceil(gSize.width)
            }
            if showChat {
                x += groupGap
                AILogo.chatGPT?.draw(in: NSRect(x: x, y: 2.5, width: 19, height: 19))
                (chatValue as NSString).draw(at: NSPoint(x: x + 19 + iconGap, y: cTextY),
                                            withAttributes: [.font: font, .foregroundColor: chatTint])
            }
            return true
        }
        img.isTemplate = false

        btn.attributedTitle = NSAttributedString()
        btn.title = ""
        btn.image = img
        btn.imagePosition = .imageOnly
        statusItem.length = NSStatusItem.variableLength
        updateCombinedTooltip()
    }

    func updateCombinedTooltip() {
        let fmt = displayDateFormatter("HH:mm")
        let dayFmt = displayDateFormatter("EEE HH:mm")
        var lines: [String] = []
        if let u = lastUsage {
            let r5 = u.fiveHourResetsAt.map { " · Resets at \(fmt.string(from: $0))" } ?? ""
            let r7 = u.sevenDayResetsAt.map { " · Resets \(dayFmt.string(from: $0))" } ?? ""
            lines.append("Claude 5h: \(String(format: "%.0f%%", max(0, 100 - u.fiveHour))) left\(r5)")
            lines.append("Claude 7d: \(String(format: "%.0f%%", max(0, 100 - u.sevenDay))) left\(r7)")
        }
        if geminiEnabled {
            if let g = lastGeminiUsage {
                let r5 = g.fiveHourResetsAt.map { " · Resets at \(fmt.string(from: $0))" } ?? ""
                let r7 = g.sevenDayResetsAt.map { " · Resets \((geminiSource == .cli ? fmt : dayFmt).string(from: $0))" } ?? ""
                lines.append("Gemini \(g.primaryTitle): \(String(format: "%.0f%%", max(0, 100 - g.fiveHour))) left\(r5)")
                lines.append("Gemini \(g.secondaryTitle): \(String(format: "%.0f%%", max(0, 100 - g.sevenDay))) left\(r7)")
            } else if let err = geminiLastError {
                lines.append("Gemini: \(err)")
            }
        }
        if chatEnabled {
            let limits = chatLimits
            for limit in limits {
                let reset = limit.reset.map { " · Resets \(dayFmt.string(from: $0))" } ?? ""
                lines.append("ChatGPT · Codex \(limit.title): \(Int(limit.remaining.rounded()))% left\(reset)")
            }
            if limits.isEmpty { lines.append("ChatGPT: Use Codex to refresh limits") }
        }
        statusItem.button?.toolTip = lines.joined(separator: "\n")
    }

    // MARK: Panel

    @objc func handleClick() {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(NSMenuItem(title: "Refresh All", action: #selector(refreshAllFromMenu), keyEquivalent: "r"))
            menu.addItem(.separator())
            menu.addItem(NSMenuItem(title: "Settings…", action: #selector(openSettingsFromMenu), keyEquivalent: ","))
            menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
            return
        }
        togglePanel()
    }

    @objc func refreshAllFromMenu() {
        fetchUsage()
        fetchChatUsage()
        if geminiEnabled { fetchGeminiUsage() }
    }
    @objc func openSettingsFromMenu() { showSettings() }

    @objc func togglePanel() {
        if let p = panel, p.isVisible { dismissPanel(); return }
        if panel == nil { buildPanel() }
        if let u = lastUsage { updateUI(u) }
        if geminiEnabled {
            if let g = lastGeminiUsage {
                updateGeminiUI(g)
            } else {
                geminiSourceBadge?.stringValue = geminiSource.badge
                geminiPrimaryRing?.titleText = geminiSource == .cli ? "PRO QUOTA" : "5-HOUR LIMIT"
                geminiSecondaryRing?.titleText = geminiSource == .cli ? "FLASH QUOTA" : "WEEKLY LIMIT"
                if let err = geminiLastError { geminiTimeLabel?.stringValue = err }
            }
        }
        updateChatPanel()
        positionAndShowPanel()
        fetchUsage()
        fetchChatUsage()
        if geminiEnabled { fetchGeminiUsage() }
    }

    func positionAndShowPanel() {
        guard let p = panel, let btn = statusItem.button, let win = btn.window else { return }
        let screen = win.convertToScreen(btn.frame)
        p.setFrameOrigin(NSPoint(x: screen.midX - UsagePanel.W / 2, y: screen.minY - UsagePanel.H - 6))
        p.makeKeyAndOrderFront(nil)

        installDismissMonitor()
    }

    func installDismissMonitor() {
        if let m = eventMonitor { NSEvent.removeMonitor(m); eventMonitor = nil }
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            // A click on our own menu bar item is handled by togglePanel(); closing here
            // would make that click reopen the panel.
            if let btn = self?.statusItem.button, let win = btn.window,
               win.convertToScreen(btn.convert(btn.bounds, to: nil)).contains(NSEvent.mouseLocation) { return }
            self?.dismissPanel()
        }
    }

    func dismissPanel() {
        panel?.orderOut(nil)
        if let m = eventMonitor { NSEvent.removeMonitor(m); eventMonitor = nil }
    }

    // MARK: Gemini Polling & Auth

    func setupGeminiIfNeeded() {
        geminiTimer?.invalidate(); geminiTimer = nil
        renderStatusIcon()
        guard geminiEnabled else { return }
        startGeminiSession()
    }

    func startGeminiSession() {
        guard geminiEnabled else { return }
        switch geminiSource {
        case .antigravity, .cli:
            startGeminiPolling()
        case .web:
            geminiWebSvc.loadUsagePage { [weak self] loggedIn in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if loggedIn {
                        self.geminiLastError = nil
                        self.startGeminiPolling()
                    } else {
                        self.geminiLastError = "Sign in"
                        self.geminiTimeLabel?.stringValue = "Sign in"
                        self.renderStatusIcon()
                    }
                }
            }
        }
    }

    func startGeminiPolling() {
        geminiTimer?.invalidate()
        guard geminiEnabled else { return }
        fetchGeminiUsage()
        geminiTimer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            self?.fetchGeminiUsage()
        }
    }

    func fetchGeminiUsage() {
        guard geminiEnabled else { return }
        switch geminiSource {
        case .antigravity:
            antigravitySvc.fetchUsage { [weak self] result in
                DispatchQueue.main.async {
                    self?.handleGeminiResult(result)
                }
            }
        case .web:
            if !geminiWebSvc.isLoggedIn {
                geminiWebSvc.loadUsagePage { [weak self] loggedIn in
                    DispatchQueue.main.async {
                        guard let self else { return }
                        if loggedIn {
                            self.fetchGeminiWebNow()
                        } else {
                            self.geminiLastError = "Sign in"
                            self.geminiTimeLabel?.stringValue = "Sign in"
                        }
                    }
                }
            } else {
                fetchGeminiWebNow()
            }
        case .cli:
            geminiCLISvc.fetchUsage { [weak self] result in
                DispatchQueue.main.async {
                    self?.handleGeminiResult(result)
                }
            }
        }
    }

    private func fetchGeminiWebNow() {
        geminiWebSvc.fetchUsage { [weak self] result in
            DispatchQueue.main.async {
                self?.handleGeminiResult(result)
            }
        }
    }

    private func handleGeminiResult(_ result: Result<UsageData, Error>) {
        switch result {
        case .success(let u):
            geminiLastError = nil
            updateGeminiUI(u)
        case .failure(let e):
            let message = displayError(e)
            geminiLastError = message
            geminiTimeLabel?.stringValue = message
            if geminiSource == .web && !geminiWebSvc.isLoggedIn {
            }
            renderStatusIcon()
        }
    }

    func updateGeminiUI(_ u: UsageData) {
        let fmt = displayDateFormatter("HH:mm")
        let dayFmt = displayDateFormatter("EEE HH:mm")
        lastGeminiUsage = u
        startHourglassTimer()

        let pLeft = max(0, 100 - u.fiveHour)
        let sLeft = max(0, 100 - u.sevenDay)
        geminiPrimaryRing?.titleText   = u.primaryTitle
        geminiPrimaryRing?.progress    = pLeft
        geminiPrimaryRing?.subText     = String(format: "%.0f%% used", u.fiveHour)
        geminiPrimaryRing?.resetText   = formattedResetCountdown(u.fiveHourResetsAt)

        geminiSecondaryRing?.titleText = u.secondaryTitle
        geminiSecondaryRing?.progress  = sLeft
        geminiSecondaryRing?.subText   = String(format: "%.0f%% used", u.sevenDay)
        geminiSecondaryRing?.resetText = formattedResetCountdown(u.sevenDayResetsAt)

        geminiTimeLabel?.stringValue = fmt.string(from: Date())
        geminiSourceBadge?.stringValue = geminiSource.badge
        renderStatusIcon()

        let pResetStr = u.fiveHourResetsAt.map { " · Resets at \(fmt.string(from: $0))" } ?? ""
        let sResetStr = u.sevenDayResetsAt.map { " · Resets \((geminiSource == .cli ? fmt : dayFmt).string(from: $0))" } ?? ""
        geminiPrimaryRing?.toolTip = "\(u.primaryTitle): \(String(format: "%.1f%%", u.fiveHour)) used · \(String(format: "%.1f%%", pLeft)) remaining\(pResetStr)"
        geminiSecondaryRing?.toolTip = "\(u.secondaryTitle): \(String(format: "%.1f%%", u.sevenDay)) used · \(String(format: "%.1f%%", sLeft)) remaining\(sResetStr)"
    }

    func showGeminiLoginWindow() {
        NSApp.setActivationPolicy(.regular)
        let glc = GeminiLoginWindowController()
        glc.onSuccess = { [weak self, weak glc] in
            guard let self else { return }
            glc?.closeAll()
            self.geminiLoginWC = nil
            if self.loginWC == nil { NSApp.setActivationPolicy(.accessory) }
            self.startGeminiSession()
        }
        glc.onClose = { [weak self] in
            guard let self else { return }
            self.geminiLoginWC = nil
            if self.loginWC == nil { NSApp.setActivationPolicy(.accessory) }
        }
        glc.show()
        geminiLoginWC = glc
    }

    func logoutGemini() {
        geminiTimer?.invalidate(); geminiTimer = nil
        dismissPanel()
        lastGeminiUsage = nil
        geminiWebSvc.isLoggedIn = false
        geminiPrimaryRing?.progress = 0; geminiPrimaryRing?.subText = ""; geminiPrimaryRing?.resetText = ""
        geminiSecondaryRing?.progress = 0; geminiSecondaryRing?.subText = ""; geminiSecondaryRing?.resetText = ""
        geminiTimeLabel?.stringValue = "Sign in"
        renderStatusIcon()

        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        store.fetchDataRecords(ofTypes: types) { [weak self] records in
            let googleRecords = records.filter {
                let n = $0.displayName.lowercased()
                return n.contains("google") || n.contains("gemini")
            }
            store.removeData(ofTypes: types, for: googleRecords) {
                DispatchQueue.main.async { self?.showGeminiLoginWindow() }
            }
        }
    }

    func buildPanel() {
        let shown = showClaudeResets ? Array(resets.prefix(4)) : []
        let resetsH: CGFloat = shown.isEmpty ? 0 : CGFloat(30 + 32 * shown.count)
        let sectionH: CGFloat = showRings ? 168 : 82
        let geminiH = geminiEnabled ? sectionH : 0
        let chatH = chatEnabled ? sectionH : 0
        let footerH: CGFloat = 38
        UsagePanel.H = footerH + sectionH + resetsH + geminiH + chatH

        let p = UsagePanel()
        let v = p.contentView!
        let W = UsagePanel.W, H = UsagePanel.H
        let cream = NSColor(red: 0.96, green: 0.92, blue: 0.82, alpha: 1)

        func section(top: CGFloat, title: String, image: NSImage?, iconSize: CGFloat = 20, first: String, second: String)
            -> (QuotaView, QuotaView, NSTextField) {
            if top < H { v.addSubview(line(x: 20, y: top, w: W - 40)) }
            let icon = NSImageView(frame: NSRect(x: 30 - iconSize / 2, y: top - 18 - iconSize / 2,
                                                 width: iconSize, height: iconSize))
            icon.image = image
            v.addSubview(icon)
            let header = lbl(title, size: 13, weight: .semibold, color: cream)
            header.frame = NSRect(x: 45, y: top - 28, width: 129, height: 18)
            v.addSubview(header)
            let time = lbl("—", size: 10, color: .lightGray)
            time.frame = NSRect(x: 175, y: top - 27, width: W - 195, height: 16)
            time.alignment = .right
            time.lineBreakMode = .byTruncatingTail
            v.addSubview(time)

            func quota(_ name: String, right: Bool) -> QuotaView {
                let frame = showRings
                    ? NSRect(x: right ? W - 140 : 10, y: top - sectionH + 2, width: 130, height: 130)
                    : NSRect(x: 14, y: top - (right ? 72 : 52), width: W - 28, height: 19)
                let view = QuotaView(frame: frame)
                view.showRing = showRings
                view.titleText = name
                v.addSubview(view)
                return view
            }
            return (quota(first, right: false), quota(second, right: true), time)
        }

        (fiveHourRing, sevenDayRing, timeLabel) = section(
            top: H, title: "Claude", image: AILogo.image(for: "claude", size: 20),
            first: "5-HOUR LIMIT", second: "WEEKLY LIMIT")

        // ── CLAUDE LIMIT RESETS ──
        let resetsBaseY = footerH + 6 + geminiH + chatH
        if !shown.isEmpty {
            let n = CGFloat(shown.count)
            let hdrY = resetsBaseY + 32 * n + 4
            let hdr = lbl("LIMIT RESETS", size: 9, weight: .semibold, color: NSColor(white: 0.38, alpha: 1))
            hdr.frame = NSRect(x: 18, y: hdrY, width: 140, height: 14)
            v.addSubview(hdr)
            let cnt = lbl("\(resets.count) available", size: 9, weight: .semibold, color: NSColor(red: 0.58, green: 0.45, blue: 1.0, alpha: 1))
            cnt.frame = NSRect(x: W - 118, y: hdrY, width: 100, height: 14)
            cnt.alignment = .right
            v.addSubview(cnt)
            let df = displayDateFormatter("MMM d · h:mm a")
            for (i, r) in shown.enumerated() {
                let y = resetsBaseY + 32 * (n - 1 - CGFloat(i))
                let card = NSView(frame: NSRect(x: 14, y: y, width: W - 28, height: 28))
                card.wantsLayer = true
                card.layer?.backgroundColor = NSColor(white: 1, alpha: 0.05).cgColor
                card.layer?.cornerRadius = 8
                v.addSubview(card)
                let isFable = r.name.hasPrefix("Fable")
                let dotColor = isFable ? NSColor(red: 0.20, green: 0.80, blue: 1.00, alpha: 1)
                                       : NSColor(red: 0.58, green: 0.45, blue: 1.00, alpha: 1)
                let dot = NSView(frame: NSRect(x: 10, y: 10, width: 8, height: 8))
                dot.wantsLayer = true
                dot.layer?.backgroundColor = dotColor.cgColor
                dot.layer?.cornerRadius = 4
                card.addSubview(dot)
                let nm = lbl(r.name, size: 11, weight: .medium, color: cream)
                nm.frame = NSRect(x: 26, y: 6, width: 90, height: 16)
                card.addSubview(nm)
                let ex = lbl(df.string(from: r.expiresAt), size: 10, weight: .regular, color: NSColor(white: 0.60, alpha: 1))
                ex.frame = NSRect(x: 112, y: 7, width: card.bounds.width - 112 - 10, height: 14)
                ex.alignment = .right
                card.addSubview(ex)
            }
        }

        if geminiEnabled {
            let cli = geminiSource == .cli
            let geminiIconSize: CGFloat = 26
            (geminiPrimaryRing, geminiSecondaryRing, geminiTimeLabel) = section(
                top: footerH + chatH + geminiH, title: "Gemini",
                image: AILogo.image(for: "gemini", size: geminiIconSize), iconSize: geminiIconSize,
                first: cli ? "PRO QUOTA" : "5-HOUR LIMIT", second: cli ? "FLASH QUOTA" : "WEEKLY LIMIT")
            let badge = lbl(geminiSource.badge, size: 9, weight: .semibold, color: .lightGray)
            badge.frame = NSRect(x: 105, y: footerH + chatH + geminiH - 26, width: 54, height: 14)
            v.addSubview(badge)
            geminiSourceBadge = badge
        } else {
            geminiPrimaryRing = nil
            geminiSecondaryRing = nil
            geminiTimeLabel = nil
            geminiSourceBadge = nil
        }

        chatRows.removeAll()
        chatDate = nil
        if chatEnabled {
            let (primary, secondary, date) = section(
                top: footerH + chatH, title: "ChatGPT · Codex", image: AILogo.chatGPT,
                first: "", second: "")
            date.toolTip = "Last Codex quota report"
            chatDate = date
            chatRows = [primary, secondary]
            updateChatPanel()
        }

        // ── FOOTER ──
        v.addSubview(line(x: 20, y: 38, w: W - 40))

        let settingsBtn = GhostButton(frame: NSRect(x: 14, y: 12, width: 76, height: 18))
        settingsBtn.title = "⚙ Settings"
        settingsBtn.onAction = { [weak self] in self?.dismissPanel(); self?.showSettings() }
        v.addSubview(settingsBtn)

        let refreshBtn = GhostButton(frame: NSRect(x: W - 76, y: 12, width: 62, height: 18))
        refreshBtn.title = "Refresh"
        refreshBtn.onAction = { [weak self] in self?.refreshAllFromMenu() }
        v.addSubview(refreshBtn)

        panel = p
    }

    // MARK: Polling

    func startPolling() {
        timer?.invalidate()
        fetchUsage()
        timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            self?.fetchUsage()
        }
    }

    func showSettings() {
        if settingsWC == nil { settingsWC = SettingsWindowController() }
        settingsWC?.onSave = { [weak self] secs in
            guard let self else { return }
            self.refreshInterval = secs
            let prevRings = self.showRings
            self.showRings = UserDefaults.standard.bool(forKey: kShowRings)
            let prevChat = self.chatEnabled
            self.chatEnabled = savedChatGPTEnabled()
            self.startChatPolling()
            let prevShowResets = self.showClaudeResets
            let prevEnabled = self.geminiEnabled
            let prevSource = self.geminiSource
            self.showClaudeResets = savedShowClaudeResets()
            self.geminiEnabled = savedGeminiEnabled()
            self.geminiSource = savedGeminiSource()

            if let u = self.lastUsage { self.updateUI(u) }
            self.startPolling()

            if prevRings != self.showRings || prevChat != self.chatEnabled || prevEnabled != self.geminiEnabled || prevSource != self.geminiSource || prevShowResets != self.showClaudeResets {
                if prevEnabled != self.geminiEnabled || prevSource != self.geminiSource {
                    self.lastGeminiUsage = nil
                    self.geminiLastError = nil
                }
                let wasVisible = self.panel?.isVisible == true
                self.dismissPanel()
                self.panel?.close(); self.panel = nil
                self.setupGeminiIfNeeded()
                if wasVisible { self.togglePanel() }
            } else if self.geminiEnabled {
                if let g = self.lastGeminiUsage { self.updateGeminiUI(g) }
                self.startGeminiPolling()
            }
            if self.loginWC == nil && self.geminiLoginWC == nil {
                NSApp.setActivationPolicy(.accessory)
            }
        }
        settingsWC?.onClose = { [weak self] in
            guard let self else { return }
            if self.loginWC == nil && self.geminiLoginWC == nil {
                NSApp.setActivationPolicy(.accessory)
            }
        }
        settingsWC?.onSignOutClaude = { [weak self] in
            self?.logout()
        }
        settingsWC?.onGeminiAuth = { [weak self] in
            guard let self else { return }
            if self.geminiWebSvc.isLoggedIn {
                self.logoutGemini()
            } else {
                self.showGeminiLoginWindow()
            }
        }
        settingsWC?.show(currentInterval: refreshInterval, geminiLoggedIn: geminiWebSvc.isLoggedIn)
        NSApp.setActivationPolicy(.regular)
    }

    func fetchUsage() {
        if svc.orgId == nil {
            afterLogin(); return
        }
        svc.fetchUsage { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success(let u): self?.updateUI(u)
                case .failure(let e):
                    self?.timeLabel?.stringValue = displayError(e)
                    if (e as NSError).code == ClaudeService.noLimitDataCode { self?.clearClaudeUsage() }
                }
            }
        }
        svc.fetchResets { [weak self] list in
            DispatchQueue.main.async {
                guard let self else { return }
                let changed = list.map { "\($0.name)\($0.expiresAt)" } != self.resets.map { "\($0.name)\($0.expiresAt)" }
                self.resets = list
                guard changed, let p = self.panel else { return }
                let wasVisible = p.isVisible
                self.dismissPanel(); p.close(); self.panel = nil
                self.buildPanel()
                if let u = self.lastUsage { self.updateUI(u) }
                if self.geminiEnabled, let g = self.lastGeminiUsage { self.updateGeminiUI(g) }
                if wasVisible { self.positionAndShowPanel() }
            }
        }
    }

    // Show "–%" instead of stale or made-up numbers when the account has no limit data
    func clearClaudeUsage() {
        lastUsage = nil
        fiveHourRing?.progress = 0; fiveHourRing?.subText = ""; fiveHourRing?.resetText = ""
        sevenDayRing?.progress = 0; sevenDayRing?.subText = ""; sevenDayRing?.resetText = ""
        renderStatusIcon()
    }

    func updateUI(_ u: UsageData) {
        let fmt = displayDateFormatter("HH:mm")
        lastUsage = u
        startHourglassTimer()
        let fiveLeft = max(0, 100 - u.fiveHour), sevenLeft = max(0, 100 - u.sevenDay)
        fiveHourRing?.progress     = fiveLeft
        fiveHourRing?.subText      = String(format: "%.0f%% used", u.fiveHour)
        fiveHourRing?.resetText    = formattedResetCountdown(u.fiveHourResetsAt)
        sevenDayRing?.progress     = sevenLeft
        sevenDayRing?.subText      = String(format: "%.0f%% used", u.sevenDay)
        let dayFmt = displayDateFormatter("EEE HH:mm")
        sevenDayRing?.resetText    = formattedResetCountdown(u.sevenDayResetsAt)
        timeLabel?.stringValue  = fmt.string(from: Date())
        renderStatusIcon(u.fiveHour)

        // Tooltips
        let fiveResetStr = u.fiveHourResetsAt.map { " · Resets at \(fmt.string(from: $0))" } ?? ""
        let sevenResetStr = u.sevenDayResetsAt.map { " · Resets \(dayFmt.string(from: $0))" } ?? ""
        fiveHourRing?.toolTip  = "5-Hour: \(String(format: "%.1f%%", u.fiveHour)) used · \(String(format: "%.1f%%", max(0, 100 - u.fiveHour))) remaining\(fiveResetStr)"
        sevenDayRing?.toolTip  = "7-Day: \(String(format: "%.1f%%", u.sevenDay)) used · \(String(format: "%.1f%%", max(0, 100 - u.sevenDay))) remaining\(sevenResetStr)"
    }

    // MARK: Login

    func showLoginWindow() {
        if let lc = loginWC {
            NSApp.setActivationPolicy(.regular)
            lc.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        NSApp.setActivationPolicy(.regular)
        let lc = LoginWindowController()
        lc.onSuccess = { [weak self, weak lc] in
            guard let self else { return }
            lc?.closeAll()
            self.loginWC = nil
            NSApp.setActivationPolicy(.accessory)
            self.svc.loadHome { [weak self] _ in
                DispatchQueue.main.async { self?.afterLogin() }
            }
        }
        lc.show()
        loginWC = lc
    }

    func logout() {
        timer?.invalidate(); timer = nil
        dismissPanel()
        panel?.close(); panel = nil
        svc.orgId = nil
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        store.fetchDataRecords(ofTypes: types) { [weak self] records in
            let claudeRecords = records.filter { $0.displayName.lowercased().contains("claude") }
            store.removeData(ofTypes: types, for: claudeRecords) {
                DispatchQueue.main.async { self?.showLoginWindow() }
            }
        }
    }

    // MARK: Helpers

    func lbl(_ s: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor) -> NSTextField {
        let f = NSTextField(labelWithString: s)
        f.font = .systemFont(ofSize: size, weight: weight)
        f.textColor = color; f.isBezeled = false; f.isEditable = false; f.backgroundColor = .clear
        return f
    }

    func line(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat = 0.5, vertical: Bool = false) -> NSView {
        let v = NSView(frame: NSRect(x: x, y: y, width: vertical ? h : w, height: vertical ? w : h))
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor(white: 1, alpha: 0.07).cgColor
        return v
    }
}

// MARK: - Entry Point

UserDefaults.standard.register(defaults: [kShowRings: false])
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
