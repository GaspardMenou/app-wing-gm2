# Installer Wing sur l’iPad depuis un Mac

Prévoir un Mac avec une version récente de Xcode compatible avec l’iPad, un câble USB et un iPad sous iPadOS 17 ou ultérieur.

1. Décompresser toute l’archive sur le Mac. Garder ensemble **Wing.xcodeproj**, **Wing.swiftpm** et **Support**. Ouvrir **Wing.xcodeproj** dans Xcode.
2. Dans **Xcode → Settings → Accounts** (ou **Apple Accounts**), ajouter ton compte Apple s’il manque.
3. Brancher et déverrouiller l’iPad. Confirmer la confiance envers le Mac. Si Xcode le demande, activer **Réglages → Confidentialité et sécurité → Mode développeur** sur l’iPad, redémarrer et confirmer.
4. Dans la colonne de gauche, sélectionner le projet bleu **Wing**, puis **TARGETS → Wing → Signing & Capabilities**. Laisser **Automatically manage signing** coché et sélectionner ton équipe sous **Team**. Une **Personal Team** suffit pour tester sur ton appareil. Si l’identifiant est déjà pris, choisir un identifiant unique dans **Bundle Identifier**.
5. En haut de Xcode, sélectionner le schéma **Wing** et ton **iPad** comme destination. Appuyer sur **⌘R**. Une fois l’app installée, son icône apparaît sur l’iPad.

## Vérifier la connexion

Commencer en démo. Pour tester la liaison sans modifier le show, choisir **Simulation** puis **Démarrer la simulation** dans Wing Relay sur Windows. Connecter les deux appareils au même réseau privé, ouvrir **Réseau** dans Wing et autoriser l’accès au réseau local. Sélectionner le PC si nécessaire puis saisir le code à huit chiffres.

Si Xcode signale une source introuvable, extraire à nouveau l’archive complète. Si l’app cesse de s’ouvrir après expiration de la signature de test, rebrancher l’iPad et relancer **⌘R**.

[Guide Apple pour exécuter une app sur appareil](https://developer.apple.com/documentation/xcode/running-your-app-in-simulator-or-on-a-device)
