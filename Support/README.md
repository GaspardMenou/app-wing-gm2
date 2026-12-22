# Compiler Wing avec xtool sous Windows

## Projets pour Swift Playground

Depuis la racine du dépôt, `python Support/playgrounds.py` produit deux ZIP locaux dans Livrables. Ouvrir en premier Wing-iPad.zip. Son lanceur SwiftUI se limite à une fenêtre et la surface est compilée dans un module local WingKit. La variante Wing-Compact.zip regroupe les sources dans un seul fichier. Aucun téléchargement de dépendance Swift n’est nécessaire. Les deux variantes répondent à une erreur ThunkCompileFailure observée dans Swift Playground 4.7 avec la version 0.3. Leur lancement dans Playground reste à confirmer.

## Compilation native

Lancer les commandes depuis la racine du dépôt dans Ubuntu sous WSL. Depuis PowerShell, dans le dossier du dépôt sur ce PC, ouvrir le shell avec `wsl -d Wing-Ubuntu -u wing`.

## Vérifier les sources sans iPad

```bash
bash Support/wing.sh check
```

Cette étape utilise Bash, Python 3, Swift et xtool. Elle vérifie la syntaxe Swift, la liste des fichiers effectivement retenus par SwiftPM et les métadonnées communes. Elle ne compile pas SwiftUI et ne contacte pas d’appareil.

## Produire une archive iOS

Avec le SDK iOS déjà configuré selon le [guide Linux et Windows de xtool 1.26.0](https://github.com/xtool-org/xtool/blob/1.26.0/Documentation/xtool.docc/Installation-Linux.md), lancer les deux étapes.

```bash
bash Support/wing.sh check && bash Support/wing.sh build
```

La commande de compilation appelle `xtool dev build --configuration release`, puis `python3 Support/pack.py`. Elle produit une archive **non signée** dans `xtool/Wing.ipa` et garde le paquet `xtool/Wing.app`. Cette méthode évite le déplacement entre le lecteur Windows et le cache Linux qui peut échouer avec `--ipa` sous WSL 1. La signature et l’installation sur appareil sont des étapes distinctes. Ne placer aucune clé ni aucun identifiant de connexion dans ce dépôt.

## Fonctionnement

Le manifeste racine expose à xtool une unique bibliothèque, Wing, selon le [modèle officiel](https://github.com/xtool-org/xtool/tree/1.26.0/Examples/DemoSimple). La cible AppModule pointe directement sur les sources du dossier `Wing.swiftpm`. Son manifeste interne reste réservé à Swift Playground. Lors d’un changement de version, synchroniser les deux champs de version de `Support/Wing-Info.plist` avec le manifeste Playground. Le fichier `xtool.yml` désigne ce complément de métadonnées pour conserver l’accès réseau local, Bonjour et l’orientation paysage sur iPad.

Sur WSL 1 avec noyau 4.4 Microsoft, SwiftPM peut rester bloqué. Si `strace` est disponible, le script l’utilise sur cette plateforme pour suivre les processus enfants et jette la sortie dans `/dev/null`. Ce contournement a permis de lire le manifeste avec Swift 6.4.4 le 22 décembre 2026. Si le contrôle échoue sans description de projet, vérifier que `strace` est installé ou utiliser WSL 2. La description est limitée à 30 secondes et la compilation à 15 minutes.
