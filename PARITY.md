# Parité Android ↔ iOS (à cocher)

API de référence (ne pas modifier le serveur ici) : `http://5.129.232.224:8787/`

| Module | Android | iOS P0/P1 (ce dossier) | iOS P2 |
|--------|---------|------------------------|--------|
| Splash 1→2→3 | OK | via WebView `/?native_sip=1&platform=ios` | — |
| Google auth | OK | via web/Firebase | + URL schemes |
| Session `/api/auth` | OK | même | même |
| Agents list | OK | même | même |
| Wallet / packs | OK | même | même |
| Stripe Checkout | sandbox→live | même flux web | Safari/ASWebAuth |
| Call start API | OK | même | + SIP Linphone |
| Bridge `AndroidSip.*` | `@JavascriptInterface` | `webkit.messageHandlers.AndroidSip` + polyfill JS | inchangé côté JS |
| Audio 2 sens | Linphone APK | **stub** SipEngine (mic session) | Linphone SDK iOS |
| Hangup + billing | OK | hangup → stub + API web | natif |
| Push notif update | OK | entitlements APNs (dev) | prod APNs |
| +18 / CGU | OK | mêmes pages legal | même |

## Bridge (parité JS)

| Méthode | Android | iOS |
|---------|---------|-----|
| `AndroidSip.dial(t)` | SipBridge | postMessage `dial` → SipEngine |
| `AndroidSip.hangup()` | OK | OK |
| `AndroidSip.toggleMute()` | OK | OK |
| `AndroidSip.isReady()` | OK | `__NIDAA_SIP_READY__` |
| `window.NIDAA_NATIVE_SIP` | inject | inject atDocumentStart |
| Status → JS | `onStatus` / evaluateJs | `AndroidSip.onStatus` + CustomEvent |

Package Android (réf.) : `com.edentik.Nidaa`  
Bundle iOS : `com.edentik.nidaa`  
Version alignée : `1.1.5` / code `17`
