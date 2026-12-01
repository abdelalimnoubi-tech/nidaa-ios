import SwiftUI
import WebKit

/// WKWebView + AndroidSip-compatible bridge so www/app.js needs zero changes.
/// iOS-only patches live in injected JS — does not modify the shared API / Android APK.
struct NidaaWebView: UIViewRepresentable {
    let url: URL

    private static let processPool = WKProcessPool()

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.processPool = Self.processPool
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.websiteDataStore = .default()
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        if #available(iOS 14.0, *) {
            cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        }
        // Append like Android (`NidaaAPK/1`) — do NOT replace UA (Google OAuth → 400)
        cfg.applicationNameForUserAgent = "NidaaIOS/\(NidaaConfig.versionName)"

        let uc = cfg.userContentController
        uc.add(context.coordinator, name: "AndroidSip")
        uc.addUserScript(WKUserScript(
            source: Self.bridgeJS,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        uc.addUserScript(WKUserScript(
            source: Self.iosUiPatchJS,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        ))

        let web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.isOpaque = true
        web.backgroundColor = .black
        web.scrollView.backgroundColor = .black
        web.customUserAgent = nil
        web.allowsBackForwardNavigationGestures = false

        context.coordinator.webView = web
        SipEngine.shared.onStatus = { [weak coord = context.coordinator] msg in
            coord?.pushStatus(msg)
        }
        SipEngine.shared.bootstrapAudio()

        web.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60))
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    /// Mirrors Android MainActivity.injectNativeSipBridge + SipBridge @JavascriptInterface.
    static let bridgeJS = """
    (function () {
      if (window.__NIDAA_IOS_BRIDGE__) return;
      window.__NIDAA_IOS_BRIDGE__ = true;
      // true → app.js prend le chemin JsSIP (media.mode jssip || native). Dial natif = stub seulement.
      window.NIDAA_NATIVE_SIP = true;
      window.NIDAA_PLATFORM = 'ios';

      function post(action, payload) {
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.AndroidSip) {
            window.webkit.messageHandlers.AndroidSip.postMessage(
              JSON.stringify(Object.assign({ action: action }, payload || {}))
            );
          }
        } catch (e) {}
      }

      window.AndroidSip = {
        dial: function (target) { post('dial', { target: String(target || '') }); },
        hangup: function () { post('hangup'); },
        toggleMute: function () { post('toggleMute'); },
        isReady: function () {
          return !!(window.__NIDAA_SIP_READY__);
        },
        getAppVersion: function () {
          return '\(NidaaConfig.versionName)';
        },
        onStatus: function (msg) {
          try {
            if (typeof window.onNativeSipStatus === 'function') {
              window.onNativeSipStatus(String(msg || ''));
            }
            var ev = new CustomEvent('nidaa-sip-status', { detail: String(msg || '') });
            window.dispatchEvent(ev);
          } catch (e) {}
        }
      };

      window.__NIDAA_SIP_READY__ = false;
      console.log('[nidaa-ios] AndroidSip bridge injected');
    })();
    """

    /// UI + SIP patches iOS only (Android APK / API inchangés).
    /// Voix iPhone = JsSIP REGISTER→INVITE (WebRTC), pas le stub Linphone.
    static let iosUiPatchJS = """
    (function () {
      if (window.__NIDAA_IOS_UI_PATCH__) return;
      window.__NIDAA_IOS_UI_PATCH__ = true;

      function hasFbSession() {
        try {
          var s = JSON.parse(localStorage.getItem('nidaa_fb_session_v1') || 'null');
          return !!(s && s.localId && s.idToken);
        } catch (e) { return false; }
      }

      function syncGoogleBusy() {
        try {
          var err = document.getElementById('auth-err');
          var btn = document.getElementById('btn-google');
          if (!btn) return;
          var txt = (err && !err.hidden) ? String(err.textContent || '') : '';
          var busy = /جاري فتح Google|جاري إعادة|Opening Google/i.test(txt);
          var onHome = !!document.querySelector('.view.active[data-view="home"]');
          var hide = busy || (hasFbSession() && onHome);
          // Toujours recliquable si pas busy — évite « clic = rien »
          if (!busy) {
            btn.disabled = false;
            btn.style.pointerEvents = '';
          }
          btn.hidden = !!hide;
          if (hide && busy) btn.disabled = true;
          btn.style.display = hide ? 'none' : '';
        } catch (e) {}
      }

      function bindSipLikeAndroidButJsSip() {
        if (!window.NidaaMedia) return;
        if (window.__nidaaIosSipBound) return;
        window.__nidaaIosSipBound = true;
        // Garder l'implémentation JsSIP (INVITE WebRTC) — ne PAS remplacer par dial stub
        if (typeof window.NidaaMedia.startSip === 'function' && !window.__nidaaWebStartSip) {
          window.__nidaaWebStartSip = window.NidaaMedia.startSip.bind(window.NidaaMedia);
        }
        var webStart = window.__nidaaWebStartSip;
        window.NidaaMedia.startMic = async function () {
          try {
            if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
              return { ok: false, error: 'no_media_devices' };
            }
            var stream = await Promise.race([
              navigator.mediaDevices.getUserMedia({ audio: true, video: false }),
              new Promise(function (_, rej) {
                setTimeout(function () { rej(new Error('ios_mic_timeout')); }, 8000);
              })
            ]);
            window.__nidaaMicStream = stream;
            return { ok: true, ios: true };
          } catch (e) {
            var note = document.getElementById('sip-note');
            if (note) note.textContent = 'ميكروفون: ' + (e && e.message ? e.message : e);
            return { ok: false, error: String(e) };
          }
        };
        window.NidaaMedia.startSip = function (opts) {
          opts = opts || {};
          window.__nidaaSipCb = {
            onProgress: opts.onProgress,
            onConfirmed: opts.onConfirmed,
            onFailed: opts.onFailed,
            onEnded: opts.onEnded
          };
          window.__nidaaLastSipOpts = opts;
          if (typeof webStart === 'function') {
            return Promise.resolve(webStart(opts)).then(function (r) {
              console.log('[nidaa-ios] JsSIP INVITE', r);
              return r;
            });
          }
          // Pas de JsSIP → échec clair (évite Calling éternel via dial_stub)
          try {
            if (opts.onFailed) opts.onFailed('jssip_missing');
          } catch (e2) {}
          return Promise.resolve({ ok: false, error: 'jssip_missing' });
        };
        window.NidaaMedia.stopSip = function () {
          try { if (window.__nidaaWebStopSip) window.__nidaaWebStopSip(); } catch (e) {}
          try { AndroidSip.hangup(); } catch (e3) {}
        };
        window.NidaaMedia.stopAll = function () {
          try { if (window.NidaaMedia.stopSip) window.NidaaMedia.stopSip(); } catch (e) {}
          try { if (window.NidaaMedia.stopMic) window.NidaaMedia.stopMic(); } catch (e4) {}
          try { AndroidSip.hangup(); } catch (e5) {}
        };
        console.log('[nidaa-ios] SIP bridge: JsSIP INVITE + secure mic', window.isSecureContext);
      }

      window.addEventListener('nidaa-sip-status', function (ev) {
        var m = String((ev && ev.detail) || '');
        if (m.indexOf('dial_stub') !== 0 && m.indexOf('dial_empty') !== 0) return;
        // Si un dial natif stub arrive: rejouer JsSIP avec derniers opts
        var opts = window.__nidaaLastSipOpts;
        if (opts && window.__nidaaWebStartSip) {
          try { window.__nidaaWebStartSip(opts); return; } catch (e) {}
        }
        try {
          var st = document.getElementById('call-state');
          if (st) st.textContent = 'Failed';
          var note = document.getElementById('sip-note');
          if (note) note.textContent = 'SIP INVITE failed';
          setTimeout(function () {
            var h = document.getElementById('btn-hang');
            if (h) h.click();
          }, 800);
        } catch (e3) {}
      });

      function boot() {
        syncGoogleBusy();
        bindSipLikeAndroidButJsSip();
        try {
          new MutationObserver(function () {
            syncGoogleBusy();
            bindSipLikeAndroidButJsSip();
          }).observe(document.documentElement, { childList: true, subtree: true, attributes: true });
        } catch (e6) {}
      }
      if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot);
      else boot();
      setTimeout(boot, 300);
      setTimeout(boot, 1200);
      setInterval(syncGoogleBusy, 500);
    })();
    """

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        private weak var authPopup: WKWebView?

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "AndroidSip" else { return }
            let dict: [String: Any]
            if let s = message.body as? String,
               let data = s.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                dict = obj
            } else if let obj = message.body as? [String: Any] {
                dict = obj
            } else {
                return
            }
            let action = (dict["action"] as? String) ?? ""
            switch action {
            case "dial":
                // Micro demandé au 1er appel seulement (pas au boot — sinon bloque Google)
                Task { await AppPermissions.requestAll() }
                SipEngine.shared.dial((dict["target"] as? String) ?? "")
            case "hangup":
                SipEngine.shared.hangup()
            case "toggleMute":
                SipEngine.shared.toggleMute()
            case "requestPermissions":
                Task { await AppPermissions.requestAll() }
            case "isReady":
                pushReady(SipEngine.shared.isReady())
            default:
                break
            }
        }

        func pushStatus(_ msg: String) {
            let escaped = msg
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
                .replacingOccurrences(of: "\n", with: " ")
            let js = """
            (function(){
              try {
                window.__NIDAA_SIP_READY__ = true;
                if (window.AndroidSip && typeof window.AndroidSip.onStatus === 'function') {
                  window.AndroidSip.onStatus('\(escaped)');
                }
              } catch(e) {}
            })();
            """
            DispatchQueue.main.async { [weak self] in
                self?.webView?.evaluateJavaScript(js, completionHandler: nil)
            }
        }

        func pushReady(_ ready: Bool) {
            let js = "window.__NIDAA_SIP_READY__ = \(ready ? "true" : "false");"
            DispatchQueue.main.async { [weak self] in
                self?.webView?.evaluateJavaScript(js, completionHandler: nil)
            }
        }

        private func dismissAuthPopup() {
            guard let popup = authPopup else { return }
            popup.removeFromSuperview()
            authPopup = nil
        }

        /// iOS 15+ : sans ça getUserMedia/JsSIP reste bloqué → Calling 00:00.
        @available(iOS 15.0, *)
        func webView(
            _ webView: WKWebView,
            requestMediaCapturePermissionFor origin: WKSecurityOrigin,
            initiatedByFrame frame: WKFrameInfo,
            type: WKMediaCaptureType,
            decisionHandler: @escaping (WKPermissionDecision) -> Void
        ) {
            decisionHandler(.grant)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if webView === self.webView {
                pushReady(SipEngine.shared.isReady())
                pushStatus("bridge_ready")
                // Re-patch si NidaaMedia a chargé après documentEnd
                webView.evaluateJavaScript(
                    """
                    (function(){
                      try {
                        if (window.NidaaMedia && typeof window.NidaaMedia.startMic === 'function' && !window.NidaaMedia.__iosMicPatched) {
                          window.NidaaMedia.__iosMicPatched = true;
                          var orig = window.NidaaMedia.startMic.bind(window.NidaaMedia);
                          window.NidaaMedia.startMic = function () {
                            return Promise.race([
                              orig(),
                              new Promise(function (resolve) {
                                setTimeout(function () { resolve({ ok: false, error: 'ios_mic_timeout' }); }, 7000);
                              })
                            ]);
                          };
                        }
                        var err = document.getElementById('auth-err');
                        var btn = document.getElementById('btn-google');
                        if (btn && err) {
                          var txt = err.hidden ? '' : String(err.textContent || '');
                          var busy = /جاري|Opening|redirect/i.test(txt);
                          btn.hidden = !!busy;
                          btn.disabled = !!busy;
                        }
                      } catch (e) {}
                    })();
                    """,
                    completionHandler: nil
                )
            }
        }

        func showLoadError(_ webView: WKWebView, error: Error) {
            // Ignore cancel / frame load interrupted (popup close)
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
            if ns.domain == "WebKitErrorDomain" && ns.code == 102 { return }
            guard webView === self.webView else {
                dismissAuthPopup()
                return
            }
            let safe = error.localizedDescription
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
                .replacingOccurrences(of: "\n", with: " ")
            let js = "document.body.innerHTML='<div style=\"color:#fff;padding:24px;font-family:sans-serif\">Nidaa load error:<br/>" + safe + "</div>';"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            showLoadError(webView, error: error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            showLoadError(webView, error: error)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let u = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            let s = u.absoluteString
            if s.hasPrefix("about:") || s.hasPrefix("blob:") || s.hasPrefix("data:") {
                decisionHandler(.allow)
                return
            }

            // Popup Google → retour API Nidaa : charger dans la WebView principale (comme Android)
            if webView === authPopup {
                let host = (u.host ?? "").lowercased()
                if host == "5.129.232.224" || s.contains("5.129.232.224:8787") {
                    self.webView?.load(URLRequest(url: u))
                    dismissAuthPopup()
                    decisionHandler(.cancel)
                    return
                }
            }

            // Keep API + Google/Firebase auth entirely inside WKWebView (Safari breaks OAuth → 400)
            if let host = u.host?.lowercased() {
                let allowSuffixes = [
                    "5.129.232.224",
                    "googleapis.com", "gstatic.com", "google.com", "googleusercontent.com",
                    "ggpht.com", "youtube.com", "ytimg.com", "googleadservices.com",
                    "firebaseapp.com", "firebaseio.com", "cloudflare.com", "stripe.com"
                ]
                let allowContains = ["google", "firebase", "gstatic", "googleapis"]
                if allowSuffixes.contains(where: { host == $0 || host.hasSuffix(".\($0)") })
                    || allowContains.contains(where: { host.contains($0) }) {
                    decisionHandler(.allow)
                    return
                }
            }
            // Default: stay in WebView for http(s) — never force Safari for auth flows
            if u.scheme == "http" || u.scheme == "https" {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.allow)
        }

        /// Vraie 2e WKWebView pour Firebase signInWithPopup (Android onCreateWindow).
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            guard navigationAction.targetFrame == nil else { return nil }

            dismissAuthPopup()

            let popup = WKWebView(frame: webView.bounds, configuration: configuration)
            popup.navigationDelegate = self
            popup.uiDelegate = self
            popup.scrollView.bounces = false
            popup.scrollView.contentInsetAdjustmentBehavior = .never
            popup.isOpaque = true
            popup.backgroundColor = .white
            popup.translatesAutoresizingMaskIntoConstraints = false

            guard let parent = webView.superview else {
                if let u = navigationAction.request.url {
                    webView.load(URLRequest(url: u))
                }
                return nil
            }

            parent.addSubview(popup)
            NSLayoutConstraint.activate([
                popup.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
                popup.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
                popup.topAnchor.constraint(equalTo: parent.topAnchor),
                popup.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
            ])
            authPopup = popup
            return popup
        }

        func webViewDidClose(_ webView: WKWebView) {
            if webView === authPopup {
                dismissAuthPopup()
            }
        }
    }
}
