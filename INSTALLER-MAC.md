# Installer Wing sur l’iPad depuis un Mac

Prévoir un Mac avec une version récente de Xcode compatible avec l’iPad, un câble USB et un iPad sous iPadOS 17 ou ultérieur.

## Reprendre depuis GitHub

```bash
git clone https://github.com/GaspardMenou/app-wing-gm2.git
cd app-wing-gm2
bash Support/mac.sh check
bash Support/mac.sh open
```

Ajouter le dossier **app-wing-gm2** entier au projet de chat. [AGENTS.md](AGENTS.md) décrit le code et les tests. Exemple de premier message à l’agent du Mac

> Lis AGENTS.md. Vérifie la compilation et le relais Windows, puis installe Wing sur mon iPad branché. Ne modifie pas le show.

## Premier lancement sur l’iPad

1. Si tu as téléchargé le ZIP, décompresser toute l’archive sur le Mac. Garder ensemble **Wing.xcodeproj**, **Wing.swiftpm** et **Support**. Ouvrir **Wing.xcodeproj** dans Xcode.
2. Dans **Xcode → Settings → Accounts** (ou **Apple Accounts**), ajouter ton compte Apple s’il manque.
3. Brancher et déverrouiller l’iPad. Confirmer la confiance envers le Mac. Si Xcode le demande, activer **Réglages → Confidentialité et sécurité → Mode développeur** sur l’iPad, redémarrer et confirmer.
4. Dans la colonne de gauche, sélectionner le projet bleu **Wing**, puis **TARGETS → Wing → Signing & Capabilities**. Laisser **Automatically manage signing** coché et sélectionner ton équipe sous **Team**. Une **Personal Team** suffit pour tester sur ton appareil. Si l’identifiant est déjà pris, choisir un identifiant unique dans **Bundle Identifier**.
5. En haut de Xcode, sélectionner le schéma **Wing** et ton **iPad** comme destination. Appuyer sur **⌘R**. Une fois l’app installée, son icône apparaît sur l’iPad.

Pour garder la signature locale, l’agent peut écrire la ligne `DEVELOPMENT_TEAM = identifiant_de_l_equipe` dans **Support/Local.xcconfig** avec l’identifiant réel de l’équipe configurée dans Xcode. Ajouter au besoin `PRODUCT_BUNDLE_IDENTIFIER = identifiant.unique`. Le fichier est ignoré par Git. Ne pas publier les réglages personnels que Xcode peut ajouter au project.pbxproj.

Après le premier jumelage, `bash Support/mac.sh install` compile, signe, installe et relance l’app sur le seul iPad disponible. Si nécessaire, identifier l’appareil localement avec `bash Support/mac.sh devices`, puis utiliser `bash Support/mac.sh install UDID`. Si l’appareil manque, vérifier Xcode → Window → Devices and Simulators. [Guide Apple des commandes devicectl](https://developer.apple.com/documentation/xcode/interacting-with-devices-using-the-command-line).

## Accès limité au PC Windows

L’application iPad et le relais se parlent sur le réseau de régie privé par Bonjour et TCP 9072. Le Mac n’est pas requis pendant l’utilisation. Une liaison séparée et facultative permet à l’agent du Mac de diagnostiquer et relancer l’écoute du relais.

1. Sur Windows, lancer WingRelay 0.5, cocher **Accès Mac via Tailscale**, puis démarrer le relais. Avec le profil Windows déjà enregistré et sa carte disponible, `WingRelay.exe --onpc --mac` fait de même. Le PC et le Mac doivent utiliser [Tailscale](https://tailscale.com/docs/reference/tailscale-cli) avec le même compte. À la première activation, un seul Mac de ce compte doit être connu. Son identité est conservée localement dans `%LOCALAPPDATA%\WingRelay\mac-node.txt`. Un changement de Mac exige une nouvelle association sur le PC.
2. Sur le Mac, ouvrir Tailscale et lancer `bash Support/mac.sh status`. Si plusieurs PC du même compte sont connectés, ajouter `--host NOM_DU_PC`. Avec l’iPad connecté, **live** indique des données fraîches et **waiting** un retour en attente. Sans iPad, le test ouvre une session de lecture de la première banque. **onpc** ou **simulation** indique le mode, **unavailable** un échec. Aucun code, mot de passe, nom de show ou niveau ne passe par ce diagnostic.
3. Si nécessaire, `bash Support/mac.sh restart` relance l’écoute TCP de Wing et garde le code. L’opération est refusée dès qu’un client est connecté. Elle ne lance pas un EXE fermé et ne redémarre ni Windows ni grandMA2. Pour retirer l’accès, arrêter le relais, décocher la case puis le redémarrer.

Le port 9073 écoute seulement sur l’IPv4 Tailscale du PC. L’application contrôle à chaque demande l’adresse et l’identité Tailscale du Mac associé. Si le test échoue, vérifier les deux appareils en ligne, la règle Tailscale et le pare-feu. Ne pas ouvrir 9073 à Internet. L’accès est accordé au Mac associé, donc aux processus qui y tournent.

## Vérifier la connexion

Commencer en démo. Pour tester la liaison sans modifier le show, choisir **Simulation** puis **Démarrer la simulation** dans Wing Relay sur Windows. Connecter les deux appareils au même réseau privé, ouvrir **Réseau** dans Wing et autoriser l’accès au réseau local. Sélectionner le PC si nécessaire puis saisir le code à huit chiffres.

Si Xcode signale une source introuvable, extraire à nouveau l’archive complète. Si l’app cesse de s’ouvrir après expiration de la signature de test, rebrancher l’iPad et relancer **⌘R**.

[Guide Apple pour exécuter une app sur appareil](https://developer.apple.com/documentation/xcode/running-your-app-in-simulator-or-on-a-device)
