# Installer Nidaa sur l’iPhone de ta femme (chemin le plus court)

## Ce que l’IA a déjà fait
- Code iOS prêt dans ce dossier
- Bridge + WebView + config Codemagic

## Ce qu’Apple interdit sans toi (impossible à automatiser)
Personne (humain ou IA) ne peut signer / installer une app iPhone **sans** :
1. Ton **Apple ID**
2. L’inscription **Apple Developer** (~99 USD / an) — paiement carte
3. Accepter les conditions Apple dans le navigateur

Sans ça : **aucun fichier installable** pour son iPhone. Ce n’est pas un bug du projet.

## Après ton inscription (5–15 min une fois payé)

Toi (ou l’IA avec ton login déjà ouvert) :
1. [developer.apple.com/account](https://developer.apple.com/account) → Membership Active
2. Compte gratuit [codemagic.io](https://codemagic.io) → connecter Git du dossier `ios/`
3. Codemagic → code signing → connecter le même Apple ID → bundle `com.edentik.nidaa`
4. Lancer le workflow → IPA → **TestFlight**
5. App Store Connect → TestFlight → inviter l’**email Apple ID de ta femme**
6. Sur son iPhone : app **TestFlight** → Accepter → Installer **نداء**

## Alternative si tu refuses les 99 $
Il faut un **Mac + câble** + son iPhone branché (profil gratuit 7 jours). Sans Mac physique : **pas d’option légale** pour un vrai iPhone.
