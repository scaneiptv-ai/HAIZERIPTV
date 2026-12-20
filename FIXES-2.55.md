# Tâche en cours — 2.55

Les trois correctifs sont **déjà écrits et commités** (`44ff1e0`). Le commit
local n'a **pas** été poussé. Ne réécris pas le code : pousse, compile,
télécharge, installe.

## Ce qui a été corrigé

**1. Le serveur ne bascule plus tout seul** — `Storage/SettingsStore.swift`,
fonction `remember(source:itemID:)`. Elle écrivait `settings.lastSourceID`,
donc jouer une chaîne rattachée à une autre playlist changeait de serveur sans
permission, rechargeait tout le catalogue et coupait la lecture. Elle n'écrit
plus que `lastChannelID`. Seule `activate()` change de serveur.

**2. Plus de blocage à 45 %** — `Services/Utilities.swift`, `Http.probe` accepte
maintenant un paramètre `timeout` (60 s par défaut), et
`Services/StalkerService.swift` ligne `liveFast` passe `timeout: 15`. Avant, la
session commune autorisait 60 s par requête : un portail muet laissait la barre
bloquée plusieurs minutes à 45 %. Désormais, au bout de 15 s, le chargement
continue avec le cache déjà affiché.

**3. Cache VLC fixe à 300 ms** — `Player/Player VLCEngine.swift`. La montée
progressive jusqu'à 1200 ms est supprimée, le palier ne bouge plus. Départ et
plafond à 300 ms.

## Ce qu'il te reste à faire, dans cet ordre

```powershell
# 1. pousser le commit (déclenche les deux workflows)
git push origin main

# 2. attendre et récupérer l'IPA
.\tools\build-ipa.ps1 -Message "deja commite" -Attendre:$true
```

Si le script bute sur un avertissement CRLF, ne t'acharne pas : fais le push à
la main, puis surveille et télécharge :

```powershell
gh run list --repo scaneiptv-ai/HAIZERIPTV --limit 2
gh run view <id> --repo scaneiptv-ai/HAIZERIPTV --log-failed
gh run download <id> --repo scaneiptv-ai/HAIZERIPTV -n HAIZERIPTVPLUS-tvOS-unsigned -D dist-2.55
```

L'artefact de l'app que l'utilisateur installe est
**HAIZERIPTVPLUS-tvOS-unsigned** (workflow `build-tvos-ipa-v2`), pas
`HAIZERIPTV-tvOS-unsigned`.

## Installation

```powershell
Copy-Item "dist-2.55\HAIZERIPTVPLUS-tvOS-unsigned.ipa" "$env:APPDATA\atvloadly\ipa\1\app.ipa" -Force
Invoke-WebRequest "http://127.0.0.1:5533/api/apps/1/reinstall" -Method POST
```

## Règles

- Ne touche pas à `writeQueue` de `CatalogCache`.
- `.interpolation` et `.antialiased` n'existent que sur `Image`, jamais sur une
  vue générique : c'est ce qui a fait échouer un build précédent.
- Si un build échoue, lis `--log-failed` avant de modifier quoi que ce soit.
  N'invente pas de correctif sans l'erreur exacte.
- Si tu es bloqué plus de deux fois sur la même erreur, arrête et signale.

## Sauvegarde

Les fichiers d'origine de cette session sont dans
`C:\Users\ghitu\Documents\deepseek-harness\default-workspace\haizer-fix\backup-poster`.
