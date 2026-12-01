import SwiftUI
import WebKit

/// WKWebView + AndroidSip bridge. iOS-only patches — no API / Android changes.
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
        cfg.applicationNameForUserAgent = "NidaaIOS/\(NidaaConfig.versionName)"

        let uc = cfg.userContentController
        // Évite crash « handler already exists » si SwiftUI recreé la vue
        uc.removeScriptMessageHandler(forName: "AndroidSip")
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

    /// Scripts: no-op hors host Nidaa (sinon injection sur accounts.google.com → plantages).
    static let bridgeJS = """
    (function () {
      try {
        var h = (location.hostname || '');
        if (h !== '5.129.232.224' && h !== 'localhost' && h !== '127.0.0.1'
            && h !== 'nidaa.5.129.232.224.sslip.io' && h !== 'nidaa.noota.it') return;
      } catch (e0) { return; }
      if (window.__NIDAA_IOS_BRIDGE__) return;
      window.__NIDAA_IOS_BRIDGE__ = true;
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
        isReady: function () { return !!(window.__NIDAA_SIP_READY__); },
        getAppVersion: function () { return '\(NidaaConfig.versionName)'; },
        onStatus: function (msg) {
          try {
            if (typeof window.onNativeSipStatus === 'function') {
              window.onNativeSipStatus(String(msg || ''));
            }
            window.dispatchEvent(new CustomEvent('nidaa-sip-status', { detail: String(msg || '') }));
          } catch (e) {}
        }
      };
      window.__NIDAA_SIP_READY__ = false;
    })();
    """

    static let iosUiPatchJS = """
    (function () {
      try {
        var h = (location.hostname || '');
        if (h !== '5.129.232.224' && h !== 'localhost' && h !== '127.0.0.1'
            && h !== 'nidaa.5.129.232.224.sslip.io' && h !== 'nidaa.noota.it') return;
      } catch (e0) { return; }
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
          if (!busy) {
            btn.disabled = false;
            btn.style.pointerEvents = '';
          }
          btn.hidden = !!hide;
          if (hide && busy) btn.disabled = true;
          btn.style.display = hide ? 'none' : '';
        } catch (e) {}
      }

      function bindSip() {
        if (!window.NidaaMedia || window.__nidaaIosSipBound) return;
        window.__nidaaIosSipBound = true;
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
            return { ok: false, error: String(e) };
          }
        };
        window.NidaaMedia.startSip = function (opts) {
          opts = opts || {};
          window.__nidaaLastSipOpts = opts;
          if (typeof webStart === 'function') return Promise.resolve(webStart(opts));
          try { if (opts.onFailed) opts.onFailed('jssip_missing'); } catch (e2) {}
          return Promise.resolve({ ok: false, error: 'jssip_missing' });
        };
      }

      function boot() {
        syncGoogleBusy();
        bindSip();
      }
      if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot);
      else boot();
      setTimeout(boot, 400);
      setTimeout(boot, 1500);
      // Pas de MutationObserver global (trop agressif pendant redirect Google)
      setInterval(function () {
        try {
          var hh = (location.hostname || '');
          if (hh === '5.129.232.224' || hh === 'nidaa.5.129.232.224.sslip.io' || hh === 'nidaa.noota.it') {
            syncGoogleBusy();
            bindSip();
          }
        } catch (e) {}
      }, 800);
    })();
    """

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?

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
            switch (dict["action"] as? String) ?? "" {
            case "dial":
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

        private func isAuthHost(_ host: String?) -> Bool {
            guard let host = host?.lowercased() else { return false }
            return host.contains("google") || host.contains("firebase") || host.contains("gstatic")
                || host.hasSuffix("googleapis.com") || host == "accounts.google.com"
        }

        private func isNidaaHost(_ host: String?) -> Bool {
            guard let host = host?.lowercased() else { return false }
            return host == "5.129.232.224"
                || host == "localhost"
                || host == "127.0.0.1"
                || host == "nidaa.5.129.232.224.sslip.io"
                || host == "nidaa.noota.it"
        }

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
            guard isNidaaHost(webView.url?.host) else { return }
            pushReady(SipEngine.shared.isReady())
            pushStatus("bridge_ready")
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleNavError(webView, error: error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleNavError(webView, error: error)
        }

        private func handleNavError(_ webView: WKWebView, error: Error) {
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
            if ns.domain == "WebKitErrorDomain" && (ns.code == 102 || ns.code == 204) { return }
            // Ne jamais écraser une page Google/Firebase (sinon « plantage » auth)
            if isAuthHost(webView.url?.host) { return }
            if let failURL = ns.userInfo[NSURLErrorFailingURLStringErrorKey] as? String {
                let low = failURL.lowercased()
                if low.contains("google") || low.contains("firebase") || low.contains("gstatic") { return }
            }
            guard isNidaaHost(webView.url?.host) || webView.url == nil else { return }
            let safe = error.localizedDescription
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
                .replacingOccurrences(of: "\n", with: " ")
            let js = "document.body.innerHTML='<div style=\"color:#fff;padding:24px;font-family:sans-serif\">Nidaa load error:<br/>" + safe + "</div>';"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            // Toujours allow — auth Google doit rester dans la WebView
            decisionHandler(.allow)
        }

        /// Pas de 2e WKWebView (source fréquente de crash) — charger dans la même vue.
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let u = navigationAction.request.url {
                webView.load(URLRequest(url: u))
            }
            return nil
        }

        func webViewDidClose(_ webView: WKWebView) {}
    }
}
