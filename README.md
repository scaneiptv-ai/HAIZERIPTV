# HAIZER IPTV — tvOS 1.2

Lecteur IPTV pour Apple TV, compilé sans Mac via GitHub Actions, installé sans câble via Sideloadly.

## Fonctions

- **Xtream Codes** : serveur + utilisateur + mot de passe, catégories live, flux HLS ou TS.
- **Playlist M3U / M3U8** : parsing `#EXTINF`, `group-title`, `tvg-logo`, `#EXTGRP`.
- **Stalker Portal (MAG / Ministra)** : handshake, token, genres, chaînes, création de lien à la lecture.
- **Télécommande entièrement réaffectable** : 11 boutons physiques × 20 actions (zapping, avance, volume, OSD, zapping plein écran, réglages, retour…).
- **Options générales** : format de flux, durée de l'OSD, logos, inversion haut/bas, reprise sur la dernière chaîne, réinitialisation des touches.
- **Zapping plein écran** avec la chaîne en cours mise en avant.

## Chaîne de fabrication (0 €)

```
projet  →  GitHub Actions (runner macOS Apple Silicon)  →  HAIZERIPTV-tvOS-unsigned.ipa
        →  PC Windows + Sideloadly  →  Apple TV (Wi-Fi)
```

### 1. Compiler

```bash
git init && git add . && git commit -m "HAIZER IPTV 1.2"
gh repo create HAIZERIPTV --public --source=. --remote=origin --push
gh workflow run build-ipa.yml
gh run watch
```

L'artifact `HAIZERIPTV-tvOS-unsigned` contient `HAIZERIPTV-tvOS-unsigned.ipa`.

### 2. Installer

1. Apple TV : _Réglages → Télécommandes et appareils → Télécommande App et appareils_ → mode appairage.
2. Sideloadly → **Pair** → saisir le code à 6 chiffres.
3. Charger l'`.ipa`, Apple ID **dédié**, **Start**.

### 3. Signature

Compte Apple gratuit = signature valable **7 jours**. Pour éviter la réinstallation manuelle :
`atvloadly` (gratuit, open source, Windows) re-signe automatiquement tant que le PC reste allumé.

## Structure

```
project.yml                     # spec XcodeGen (le .xcodeproj est généré)
.github/workflows/build-ipa.yml # compilation + packaging IPA
HAIZERIPTV/
  App/          point d'entrée, navigation
  Models/       chaînes, sources, télécommande
  Services/     Xtream, M3U, Stalker
  Storage/      réglages persistés, bibliothèque
  Player/       AVPlayer, OSD, zapping
  Views/        accueil, chaînes, sources, réglages, télécommande
```

## Notes techniques

- Cible tvOS 17.0, SwiftUI, arm64 uniquement.
- `NSAllowsArbitraryLoads` activé : beaucoup de serveurs IPTV sont en HTTP simple.
- Aucun paiement, aucun achat intégré, aucune télémétrie.
