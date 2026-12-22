# Wing pour grandMA2 onPC

Prototype du 22 décembre 2026. La tablette remplace une surface de commande à l’écran. Elle ne débloque aucun paramètre DMX et ne remplace pas le matériel MA pour les sorties. Les Wings USB restent reliées au PC.

## Wing 0.5.1 · Relais Windows et iPad

Sur iPad, ouvrir [Wing-iPad.zip](https://github.com/GaspardMenou/app-wing-gm2/releases/download/v0.5.1-alpha.1/Wing-iPad.zip) dans Fichiers puis lancer **Wing-051.swiftpm** avec Swift Playground. Sur Windows, lancer [WingRelay.exe](https://github.com/GaspardMenou/app-wing-gm2/releases/download/v0.5.1-alpha.1/WingRelay.exe). Sur Mac, ouvrir le [projet Xcode](https://github.com/GaspardMenou/app-wing-gm2/releases/download/v0.5.1-alpha.1/Wing-Mac.zip) et suivre [le guide de signature](INSTALLER-MAC.md).

Pour reprendre le développement sur Mac, cloner le dépôt entier, ajouter sa racine à l’agent et lire [AGENTS.md](AGENTS.md). Ouvrir Wing.xcodeproj. Les commandes de compilation, d’installation USB et de diagnostic Windows sont dans [INSTALLER-MAC.md](INSTALLER-MAC.md).

Le Mac associé peut demander une mise à jour de Wing Relay par Tailscale si le PC l’autorise. La première installation de la 0.5.1 se fait sur Windows. Le [guide Mac](INSTALLER-MAC.md#mettre-à-jour-wing-relay) explique comment activer cette option. Le réseau de régie reste la liaison entre l’iPad et le PC.

Sur l’iPad, **Simulation** identifie le relais de test, **Démo** le mode local et **onPC** la console. Si le mode du relais change pendant une coupure, Wing revient en lecture seule. Le verrou manuel reste actif en démo quand on change de banque.

L’écran **Encodage** affiche six exécuteurs avec faders et trois touches chacun sous les quatre encodeurs. **Sélection** ouvre une page dédiée aux groupes, fixtures, presets et effets. Les boutons latéraux ouvrent directement chaque catégorie. Utiliser **Live 6** ou **Live 15** pour les autres vues.

1. Installer les deux composants 0.5.1. Sur l’iPad, toucher **Réseau**, sélectionner le PC, saisir le code de jumelage et toucher **Activer**. L’indication MA2 dans la barre verte signale la gestion des touches par le relais et le retour de la console. La simulation et l’ancien relais utilisent un clavier local simplifié.
2. En fonctionnement normal, les touches partent dès l’appui. Les [raccourcis grandMA2 3.9](https://help.malighting.com/grandMA2/en/help/key_keys_key_overview.html) sont interprétés par la session Web Remote. **At ×2** rappelle [Normal](https://help.malighting.com/grandMA2/en/help/key_keyword_normal.html) selon le profil, **Full** demande 100 %. **Goto ×2** donne Load. **Please** reste utile pour terminer une saisie numérique. Esc annule la ligne. La roue jaune et la correction ⌫ préparent une ligne locale.
3. **Assign ×2** permet de [renommer](https://help.malighting.com/grandMA2/en/help/key_keyword_label.html), **Assign ×3** de [colorer](https://help.malighting.com/grandMA2/en/help/key_keyword_appearance.html). Toucher ensuite la cible dans Sélection ou un bouton E de la banque. On peut aussi entrer le type, le numéro puis Please. Le clavier iPadOS ou le sélecteur de couleur apparaît pour un objet compatible. Une affectation peut se composer avec **Assign Sequ 2** puis le bouton d’un exécuteur. Vérifier les droits et les éventuelles demandes de la console. Les menus, les appuis longs et les combinaisons simultanées d’une surface matérielle ne sont pas tous reproduits.
4. **Masters** permet de choisir dans la banque visible un exécuteur déjà affecté au Grand Master sur MA2. Wing ne peut pas vérifier son affectation. Sans association, le fader et B.O. restent inactifs. B.O. demande confirmation avant de descendre l’exécuteur choisi à zéro. L’association est temporaire.

L’interface est une adaptation tactile. Elle ne reproduit ni les menus système de MA2, ni la totalité des couches et confirmations de la console. L’indication « Envoyé » indique uniquement un envoi par la tablette.

## Relais pour Windows

L’application de bureau affiche le nom du PC, son interface réseau et le code de jumelage une fois le relais prêt. Le mode **Simulation** fonctionne sans identifiants. Le mode **onPC** utilise le compte Web Remote du show. Décocher la mémorisation efface le profil enregistré dans le coffre Windows.

Le moniteur reproduit les six ou quinze faders, l’état des commandes et les encodeurs reçus. Il ne commande pas le show. Une perte de retour efface les niveaux après 800 ms. Le bouton **Tester la lecture** affiche un instantané de six faders sans ouvrir le relais. Pour changer de mode, arrêter le relais.

Le [guide xtool](Support/README.md) utilise les mêmes sources que Playgrounds. Sous Windows, la construction d’une IPA et la signature Apple sont deux étapes distinctes. Une IPA non signée ne s’installe pas directement.

## Sélections et encodeurs

Utiliser le ZIP et le relais de la **même version**. Connexion propose le clavier iPadOS et, en secours, le pavé intégré. Sur Windows, la case Mémoriser utilise le Gestionnaire d’identifiants dès le test de lecture ou le démarrage du relais. Le mot de passe MA reste sur Windows.

Après un premier retour valide, le code de jumelage reste en mémoire pendant la session. Après perte du Wi-Fi, Wing réessaie après 1, 2, 4 puis 8 secondes, sans rejouer les gestes. Si le mode du relais reste le même, les commandes précédemment activées reviennent au premier retour valide de la banque. Un verrouillage volontaire reste en vigueur. Déconnecter ou passer en démo arrête les tentatives. Si l’app a été fermée ou le relais redémarré, saisir à nouveau le code. Windows affiche séparément le dernier niveau demandé par l’iPad et le niveau lu sur onPC.

Depuis les deux surfaces, ouvrir **Sélection**. Les pages proposent 24 cases et un accès numérique. Les noms et les états dépendent des données du show. Les effets sont accessibles par numéro sur MA2, le client Web Remote local n’expose pas de grille d’effets. Les données de démonstration sont fictives. Les presets utilisent la catégorie active dans MA2 en lecture seule. Une fois les commandes activées, ouvrir une catégorie de presets sélectionne le type correspondant sur la console.

Dans **Command Wing**, tourner le bord de chaque molette ou glisser verticalement au centre. Le mode Fin envoie la résolution fine de MA2. Le relais utilise les attributs des réponses presetTypes, en privilégiant la fonction sélectionnée, avec quatre attributs visibles. L’absence de Pan et Tilt est normale sur un PAR fixe en simulation. Le choix de Position, Dimmer, Color ou d’un autre type depuis l’iPad revient à la couche Value. Un effet choisi depuis la grille ou par numéro demande la couche EffectSpeed. Le menu voisin permet de choisir la phase, les niveaux bas et haut ou une autre [couche d’encodeur MA2](https://help.malighting.com/grandMA2/en/help/key_keyword_layer.html). Le nom de couche indique la demande de Wing, sans confirmation d’un changement externe de couche. Le moteur de démonstration n’émule pas les valeurs physiques des appareils.

Pour le show, créer un utilisateur dédié dans Setup → User & Profiles Setup. Le compte Administrator intégré est refusé par Web Remote. Le droit Playback peut limiter l’accès au programmeur. Vérifier les droits nécessaires pour régler les attributs sur un show de test. Garder un réseau isolé.

## Détection du PC

Sur Windows, sélectionner la carte réseau de régie puis cliquer sur **Simulation** puis **Démarrer la simulation**. Sur l’iPad, toucher **Démo**. Wing découvre les relais actifs sur le réseau local via Bonjour (`_wing-gm2._tcp`). Un relais unique est présélectionné. Si plusieurs apparaissent, choisir le PC par son nom. Vérifier le nom puis saisir le code à huit chiffres affiché sur ce PC. Aucun identifiant ne figure dans l’annonce.

Le fader 1 « Auto PC » oscille et les autres faders renvoient les gestes vers le PC après activation. Ce test n’ouvre aucune connexion au show. Cliquer sur Arrêter avant de passer au relais réel. Si le réseau filtre le multicast ou si le relais est en version 0.1, activer **Saisir l’adresse IP**. Les deux appareils doivent pouvoir communiquer sur TCP 9072. Bonjour utilise UDP 5353. La découverte reste facultative.

## Premier essai

1. Sur iPad, décompresser `Wing-iPad.zip` dans Fichiers et ouvrir `Wing-051.swiftpm` dans Swift Playground. Lancer en paysage, en plein écran, sur iPadOS 17 ou ultérieur. Si le projet ne démarre pas, essayer `Wing-Compact.zip` puis `Wing-051-Compact.swiftpm`. Conserver l’ancienne version séparément.
2. En démo, passer de Command Wing à Fader Wing. Les six ou quinze faders se déplacent par glissement relatif. Le pavé compose une ligne locale. « Please » la valide, « Reset » efface la saisie. En démo, la commande reste affichée sans être exécutée.
3. Sur un show de test hors exploitation, ouvrir grandMA2 onPC. Dans Setup → Console → Global Settings → Remotes, choisir Login Enabled. Utiliser un utilisateur de show dédié autorisé pour Web Remote. Vérifier son accès dans un navigateur sur le PC.
4. Lancer `WingRelay.exe` sur Windows. Choisir l’adresse IPv4 de la carte reliée à l’iPad. Laisser 127.0.0.1 pour onPC sur le même PC. Entrer les identifiants du show sur le PC et cliquer sur « Tester la lecture ». Les six premières positions de la page 1 doivent apparaître. Un tiret indique un niveau indisponible.
5. Démarrer le relais. Dans Wing, toucher le bouton réseau « Démo », autoriser le réseau local, sélectionner le PC puis saisir le code affiché. Un seul client à la fois. Ne pas exposer ce port à Internet. OSC et Web Remote circulent sans chiffrement, sur un réseau de régie privé et isolé.
6. Rester en lecture seule. Choisir la même page et les mêmes exécuteurs que la Wing. Faire bouger un fader physique et vérifier le sens et la valeur sur l’iPad. La page est choisie sur la tablette indépendamment de la page physique. L’iPad suit la valeur remontée par onPC, pas la position mécanique si elle est découplée.
7. Sur un exécuteur de test sans sortie de scène, activer les commandes. Vérifier un seul fader puis un bouton à maintien. Les étiquettes des trois boutons dépendent du show. Vérifier que le mode choisi revient après un changement de banque. Une commande envoyée ne garantit pas son exécution. Contrôler le retour MA sur le PC.
8. Arrêter le relais et remettre Remotes dans son état initial. Une rupture réseau déclenche une tentative de relâchement des boutons maintenus si onPC reste accessible. En cas de coupure du PC ou d’onPC, contrôler manuellement leur état.

## Architecture et choix

- iPad ↔ PC via OSC 1.0 sur TCP, préfixe de taille sur 4 octets en ordre réseau. Les adresses /wing/hello, /wing/bank, /wing/arm, /wing/fader, /wing/key, /wing/press, /wing/program, /wing/command et /wing/ping desservent le relais. /wing/state et /wing/error renvoient une chaîne OSC. L’état est un instantané JSON. Pages et exécuteurs sont indexés à partir de zéro sur le fil. L’interface commence à 1.
- PC ↔ onPC via WebSocket local. L’adaptateur reprend le format observé dans le client Web Remote de la 3.9.63.6. Il demande les playbacks toutes les 60 ms après réception de la réponse précédente. Le débit réel reste à mesurer. La tablette interrompt la session après 800 ms sans retour en fonctionnement normal. Aucun réenvoi automatique de commande après reconnexion.
- Le Web Remote est documenté, son format WebSocket interne peut évoluer. Une connexion directe iPad → Web Remote serait possible à étudier, mais le relais isole ce format et conserve le compte MA côté PC. Le MSC sur Ethernet renvoie seulement certaines positions. Telnet sert aux commandes sans offrir directement un miroir complet des playbacks. Un plugin Lua impliquerait du code dans chaque show. Le relais actuel ne nécessite aucun plugin de show.

## Vérification au 22 décembre 2026

Les essais sur onPC 3.9.63.6 ont vérifié le retour des niveaux et des mots-clés après Assign, Goto, Select, Preset et la saisie de numéros. Sous Windows, les 36 tests couvrent notamment les échanges simulés, le coffre et le redémarrage du relais. Les tests Swift couvrent la reconnexion, les touches et les cibles. Le projet pour Swift Playground a été compilé pour iPad arm64 hors appareil. Restent à tester sur matériel la signature Apple, l’interface tactile 0.5, la liaison depuis un vrai Mac et les éditions de show.

## Développement sous Windows

Avec Python 3.13 et uv, depuis la racine du projet, exécuter au choix les commandes suivantes.

```powershell
uv run --no-project --with-requirements PC/requirements.txt python PC/wing.py
uv run --no-project --with-requirements PC/requirements.txt python -m unittest discover -s PC -v
uv run --no-project --with-requirements PC/requirements.txt --with pyinstaller pyinstaller --icon PC/Wing.ico --collect-all zeroconf --onefile --windowed --name WingRelay --distpath Livrables --workpath .build PC/wing.py
python Support/playgrounds.py
```

## Références consultées le 22 décembre 2026

[Présentation FaderBay](https://faderbay.com/) · [Télécommandes MA2 3.9](https://help.malighting.com/grandMA2/en/help/key_remote_control.html) · [Web Remote](https://help.malighting.com/grandMA2/en/help/key_remote_control_web_remote.html) · [MSC](https://help.malighting.com/grandMA2/en/help/key_remote_control_msc.html) · [OSC dans MA3](https://help.malighting.com/grandMA3/2.4/HTML/remote_inputs_osc.html).
