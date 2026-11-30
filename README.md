# Nidaa iOS — 30_11_2026

Même produit qu’Android, **arbre isolé** (`nidaa_ios` seulement).  
Android live `C:\projet_nidaa\friends_call_arabe` + API `:8787` = **ne pas toucher**.

## État actuel (attaque P0+P1)

| Fichier | Rôle |
|---------|------|
| `project.yml` | XcodeGen → `Nidaa.xcodeproj` |
| `Nidaa/NidaaWebView.swift` | WKWebView + polyfill `window.AndroidSip` |
| `Nidaa/SipEngine.swift` | P1 stub audio ; P2 = Linphone |
| `Nidaa/Config.swift` | `API_BASE` / SIP host = mêmes valeurs Android |
| `codemagic.yaml` | build cloud Mac |

URL chargée : `http://5.129.232.224:8787/?native_sip=1&platform=ios`

## Build sans Mac local

1. Apple Developer + signing Codemagic  
2. Repo pointant sur ce dossier `ios/`  
3. Workflow `nidaa-ios` → IPA  

```bash
# Sur Mac / CI :
cd ios && brew install xcodegen && xcodegen generate
open Nidaa.xcodeproj
```

## Prochaine étape P2

Intégrer `linphone-sdk-ios` dans `project.yml` et remplacer les stubs `dial`/`hangup`/`toggleMute` dans `SipEngine.swift` (même peer Asterisk que l’APK).
