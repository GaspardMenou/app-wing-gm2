# Wing · reprise du développement

Répondre en français. Lire INSTALLER-MAC.md avant de travailler sur appareil. Vérifier la branche, les différences indexées ou non et les fichiers non suivis. Préserver les changements locaux de signature. Partir de main à jour ou du worktree dédié à la tâche. Le dépôt est public.

## Première session sur le Mac

1. Vérifier Xcode complet, puis lancer `bash Support/mac.sh check`. Cette commande compile la cible iPad sans signature et joue les tests Swift. Si la sélection des outils est incorrecte, choisir Xcode dans Settings → Locations. Ouvrir `Wing.xcodeproj` via `bash Support/mac.sh open`. Le Package.swift racine sert à xtool.
2. Exécuter `bash Support/mac.sh status` pour le diagnostic du relais Windows si Tailscale est disponible. Ne jamais coller le résultat brut de tailscale status, les identifiants d’appareils, le code de jumelage ou des données de show dans Git ou les journaux partagés.
3. Quand l’installation sur iPad est demandée, vérifier le jumelage et la signature automatique puis lancer `bash Support/mac.sh install`. L’installation utilise le compte Apple configuré dans Xcode, installe et relance Wing sur un seul iPad. Si plusieurs appareils correspondent, utiliser l’UDID local de la destination choisie. La confiance, le mode développeur et l’ajout du compte Apple sont des étapes utilisateur. Ne jamais demander le mot de passe.
4. Si nécessaire et autorisé, `bash Support/mac.sh restart` redémarre uniquement l’écoute du relais ouvert. Un client connecté bloque ce redémarrage. Si Windows est éteint ou que l’application est fermée, il faut la rouvrir sur le PC. Aucun accès distant au bureau, à la console système ou aux fichiers Windows. Tester en simulation avant toute écriture réelle. Ne pas modifier le show pour un simple diagnostic.

## Carte du dépôt

- `Wing.swiftpm/` est la source commune SwiftUI. Wing.swift gère la surface, les faders, Bonjour et la connexion. Link.swift contient Desk, les trames OSC et l’état de reconnexion. EncodingDesk.swift gère le clavier principal. LibraryView.swift contient la page de sélection. MAEncoders.swift et Encoders.swift gèrent les molettes. Playback.swift décrit banques et tranches.
- Tout nouveau fichier Swift doit appartenir à la cible Wing dans le projet Xcode, au paquet Playground et au paquet xtool. Maintenir les permissions Bonjour et réseau local dans Support/Wing-Info.plist et Wing.swiftpm/Package.swift. Garder les surcharges personnelles dans Support/Local.xcconfig ignoré par Git.
- `PC/wing.py` pilote Qt et les serveurs. relay.py traite OSC sur TCP 9072, console.py dialogue avec Web Remote, surface.py et library.py traitent les sélections, settings.py utilise le coffre Windows. mac_access.py expose seulement le diagnostic et la relance sur TCP 9073 via Tailscale avec identité vérifiée. Le client Mac est Support/pc.py.
- Pour toute évolution du protocole, modifier et tester les deux extrémités. Protéger la première connexion en lecture seule, conserver un verrouillage manuel, attendre des données fraîches de la bonne banque et ne jamais rejouer un geste après une coupure. Conserver les appuis natifs MA2 et le retour textuel même si le texte accompagne une réponse de playback. Ne jamais accepter de shell ou de commandes arbitraires dans le canal de maintenance.

## Tests et état de référence du 22 décembre 2026

- Windows depuis la racine avec Python 3.13 et uv, utiliser `uv run --no-project --with-requirements PC/requirements.txt python -m unittest discover -s PC`. Le test du coffre réel est réservé à Windows. Vérifier le binaire avec `WingRelay.exe --smoke-test`. Les changements Python nécessitent un nouveau relais sur Windows, le Mac ne déploie pas de code distant.
- `python3 Support/playgrounds.py` régénère les ZIP de secours depuis les sources. Les fichiers Livrables, .build, graphify-out et les informations locales restent hors Git.
- Wing 0.5 a été testé depuis Windows avec onPC 3.9.63.6. Retours réels de Assign ×3, Goto ×2 et saisie numérique. L’édition d’un nom ou d’une couleur sur le show reste à valider. Sur appareil, vérifier d’abord les six faders sous les molettes et la page Sélection. Ensuite tester la reprise des commandes et du verrou après veille. Sur la connexion réelle, vérifier avec l’utilisateur le retour des niveaux et un exécuteur sans risque. Distinguer une compilation réussie d’un essai physique.
