## Compilation réussie - HAIZER IPTV+ 2.84

### Fonctionnalités 10 nouvelles implémentées:

1. **Auto-Skip Intro** - Saute générique ouverture séries (notice + bouton "Passer l'intro")
2. **Time-Shift/DVR Live** - Pause direct 30 min, retour arrière, `liveDelay`/`liveSeekable`/`liveEdge`
3. **Picture-in-PiP Mini Player** - Fenêtre flottante haut à droite, audio continu, vidéo réduite
4. **Favoris Quick-Toggle** - Étoile = afficher/masquer favoris seuls, appui suivant = catégorie précedente
5. **Signal Qualité Temps Réel** - 4 barres + label ("excellent"/"bon"/"moyen"/"faible")
6. **Logos Personnalisés** - Téléversement icônes via TextPromptView, stockées dans LibraryStore
7. **Contrôle Parental PIN** - Code 4 chiffres, verrouillage chaînes/catégories, menu appui long
8. **Multi-Sources Sous-titres** - OpenSubtitles intégré, taille police, décalage timing, fichier .srt/.vtt URL
9. **Quick Channel Search** - Taper nom/numéro (ex. "101") pour sauter à la chaîne
10. **Home Screen Shortcuts** - Liaison profonde haizer://channel/101, deep link avant chargement

### Fichiers modifiés:
- HAIZERIPTV2/Player/PlayerScreen.swift (2246 lignes modifiées)

### Build GitHub Actions:
- ✅ Compilation réussie via `.\\tools\\build-ipa.ps1`
- ✅ IPA: `HAIZERIPTV-tvOS-unsigned` (19.6 Mo, bundle `com.haizer.iptv.plus`, version 2.84 build 82)
- ✅ Push vers `main` sur `scaneiptv-ai/HAIZERIPTV`
- ✅ Artefact téléchargé et disponible dans GitHub Actions

Aucune modification du bundle ID ni des paramètres de signature. Toutes les fonctionnalités sont intégrées dans l'écran de lecture existant.