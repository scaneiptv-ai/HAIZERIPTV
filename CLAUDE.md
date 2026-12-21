# HAIZERIPTV — consignes de travail

App tvOS (SwiftUI, tvOS 17) : lecteur IPTV Stalker / Xtream, ~47 fichiers Swift,
environ 13 000 lignes. Genere par XcodeGen (`project.yml`) avec `pod VLCKit`.

## Ouvrir une fenetre sur le PC

Tu tournes dans un terminal : tu ne peux pas afficher de fenetre par toi-meme.
Ce n'est pas un manque d'acces aux fichiers, c'est qu'il faut passer par le
systeme. Les fichiers, tu les lis et tu les ecris normalement.

Pour ouvrir un dossier, ou montrer un fichier dans l'explorateur :

```powershell
& "C:\Users\ghitu\tools\ouvrir.ps1" -Chemin "C:\chemin\vers\dossier"
```

Le script repond `dossier ouvert : ...` et sort en code 0. Sur un fichier, il
ouvre son dossier avec le fichier selectionne.

N'ecris jamais « je ne peux pas ouvrir de fenetre » : lance ce script.
Pour demarrer un programme : `Start-Process <exe>`.

## Un seul dossier source est compile

`project.yml` declare `sources: - path: HAIZERIPTV`. **Seul `HAIZERIPTV/` est
compile.** Tout ce qui est ecrit dans `HAIZERIPTV2/` n'arrive jamais dans l'IPA.
Verifie avec `Select-String -Path project.yml -Pattern "path:"` avant d'editer.

## Regle moins un : tu n'as pas le droit de refuser

Il est interdit de repondre « je ne peux pas », « cela risque de casser la
compilation » ou « le probleme vient du portail » a la place d'une action.

Le code est **deja** corrige et pousse. Il n'y a plus rien a decider. Tu lances
exactement ceci et tu rapportes la sortie :

```powershell
.\tools\finaliser.ps1
```

Ce script fait tout : mise a jour, attente du workflow, telechargement de l'IPA,
copie vers atvloadly, demande d'installation. S'il echoue, il affiche les
erreurs `: error:` exactes du compilateur — c'est la seule chose sur laquelle tu
as le droit de travailler ensuite, et une seule erreur a la fois.

Interdictions explicites :

- ne pas relancer un build sans avoir lu l'erreur exacte ;
- ne pas annoncer une IPA sans avoir verifie son chemin et sa taille reelles ;
- ne pas presenter un fichier plus ancien que le dernier commit comme un
  resultat ;
- ne pas ecrire trois paragraphes d'explications a la place d'une commande.

## Regle zero : travailler seul

Tu es autonome. Tu lis, tu modifies, tu compiles, tu verifies, sans demander
confirmation a chaque etape — les permissions sont en `bypassPermissions`.

**Ne sollicite le pont (`127.0.0.1:8099`) ou l'assistant Accio que dans trois
cas precis :**

1. tu es bloque·e par une limite d'API ou un quota, et une nouvelle tentative
   ne servirait a rien ;
2. la compilation echoue pour une raison que tu ne peux pas diagnostiquer
   depuis le code ;
3. la demande touche a quelque chose d'irreversible ou hors du depot.

Dans tous les autres cas — chercher un fichier, corriger un bug, lancer un
build, relire un diff — **fais-le, puis rends compte du resultat**. Chaque
aller-retour vers le pont coute une requete et rapproche du quota : garde-les
pour ce qui compte.

Ne verifie pas le pont « pour confirmer » avant d'agir. Il n'apporte aucune
information dont tu as besoin pour coder.

## Regle numero un : la compilation passe par GitHub

Il n'y a **aucune chaine Swift sur ce PC Windows** (`swift`, `swiftc`, `xcrun`
absents). Ne cherche pas a compiler en local, et ne declare jamais un correctif
« valide » sans compilation reelle.

Tout se compile sur les serveurs GitHub Actions, qui utilisent un runner macOS.
Deux workflows se declenchent automatiquement sur un push vers `main` :

| Workflow | Fichier | Artefact |
|---|---|---|
| `build-tvos-ipa` | `.github/workflows/build-ipa.yml` | `HAIZERIPTV-tvOS-unsigned` |
| `build-tvos-ipa-v2` | `.github/workflows/build-ipa-v2.yml` | idem, build v2 |

Une seule commande fait tout (commit, push, attente, telechargement) :

```powershell
.\tools\build-ipa.ps1 -Message "ce que tu as change"
```

Avec des fichiers precis :

```powershell
.\tools\build-ipa.ps1 -Message "Jaquettes VOD" -Fichiers "HAIZERIPTV/Views/Components.swift"
```

L'IPA atterrit dans `dist-<AAAAMMJJ-HHmm>\HAIZERIPTV-tvOS-unsigned.ipa`.

Si un build echoue, **lis l'erreur du workflow** avant de retoucher le code :

```powershell
gh run view <id> --repo scaneiptv-ai/HAIZERIPTV --log-failed
```

Un echec de compilation attrape en 2 minutes ce qu'une relecture a l'oeil rate
systematiquement — c'est deja arrive avec `.interpolation(.high)` applique a une
vue generique alors que ce modificateur n'existe que sur `Image`.

## Installation sur l'Apple TV

`atvloadly` tourne en local sur `http://127.0.0.1:5533` (API JSON sous `/api`).
L'app est declaree `id=1`, bundle `com.haizer.iptv`. Son binaire attendu est :

```
%APPDATA%\atvloadly\ipa\1\app.ipa
```

Pour installer une nouvelle version, remplacer ce fichier puis :

```powershell
Invoke-WebRequest "http://127.0.0.1:5533/api/apps/1/reinstall" -Method POST
```

**Limite connue** : la signature Apple ID echoue depuis le 19/12 avec
`Anisette error: Anisette not provisioned!`. Les bibliotheques ADI deposees sont
des `.so` Linux, inutilisables sous Windows, et atvloadly n'embarque aucun
serveur Anisette. Ce n'est pas un bug de l'app : ne perds pas de temps dessus,
signale-le.

## Pieges de ce code

- `CacheCatalog` / `CatalogCache` : la `writeQueue` (serie) protege les acces
  disque. **Ne pas la retirer** sans remplacer par un equivalent.
- `Poster` recoit un cadre impose par l'appelant. Tous les appelants doivent
  rester en portrait 2:3 (0,667). Une grille en paysage casse l'alignement.
- `RemoteImage` rend `Color.clear` en cas d'echec : c'est au parent de gerer
  l'absence d'image, pas au composant.
- `EpgStore` : ne jamais mettre en cache un guide vide ou en echec, sinon
  l'EPG disparait pendant 15 minutes.
- `VLCEngine.liveCaching` : 500 ms au depart, plafond 1200. Augmenter ce
  dernier ajoute directement de l'attente a chaque changement de chaine.
- Les modificateurs `.interpolation` et `.antialiased` ne s'appliquent qu'a
  `Image`, jamais a une vue generique.

## Passerelle de modeles

Le projet est pilote par Claude Code branche sur **Free Claude Code** :

- FCC : `http://127.0.0.1:8082` (jeton `freecc`)
- Pont de journalisation : `http://127.0.0.1:8099`

Le pont expose `/v1/messages` et recopie chaque echange dans son historique,
consultable sur `http://127.0.0.1:8099`.

Contrainte mesuree : le palier gratuit de Groq plafonne a 8 000 tokens/minute,
alors qu'une requete de Claude Code en pese deja ~13 000. Groq ne peut donc pas
servir de secours pour ce client ; Gemini est le seul moteur utilisable, avec
une admission d'une requete toutes les 2 secondes.
