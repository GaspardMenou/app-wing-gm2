# Wing pour grandMA2 onPC

Prototype du 22 décembre 2026. La tablette remplace une surface de commande à l’écran. Elle ne débloque aucun paramètre DMX et ne remplace pas le matériel MA pour les sorties. Les Wings USB restent reliées au PC.

## Wing 0.4 · Encodage et live

Sur iPad, ouvrir [Wing-iPad.zip](https://github.com/GaspardMenou/app-wing-gm2/releases/download/v0.4.0-alpha.1/Wing-iPad.zip) dans Fichiers puis lancer **Wing-040.swiftpm** avec Swift Playground. Sur Windows, lancer [WingRelay.exe](https://github.com/GaspardMenou/app-wing-gm2/releases/download/v0.4.0-alpha.1/WingRelay.exe). Sur Mac, ouvrir le [projet Xcode](https://github.com/GaspardMenou/app-wing-gm2/releases/download/v0.4.0-alpha.1/Wing-Mac.zip) et suivre [le guide de signature](INSTALLER-MAC.md).

L’écran **Encodage** s’ouvre par défaut. La barre verte regroupe la ligne de commande, l’accès au réseau et le verrou. Les touches de droite ouvrent les grilles Group, Fixture, Preset et Effect. Les vues **Live 6** et **Live 15** conservent les surfaces précédentes. Revenir avec **Encodage**. La grille de 24 cases et les six exécuteurs correspondent à la banque de Wing et non aux emplacements d’une vue sauvegardée du show.

1. Dans la barre verte, toucher **Démo** ou utiliser **Réseau**. Choisir le PC et saisir le code de jumelage. Appuyer sur **Activer** pour autoriser les commandes.
2. Choisir un groupe ou une fixture dans la grille, puis un type d’attribut et une couche. La roue jaune prépare une valeur At à valider avec **Please**. Les petits cadrans du haut appliquent directement les variations d’attribut.
3. Les commandes se composent sur la barre verte, par exemple **Fixture 1 Thru 4 At 50 Please**. Utiliser **Esc** pour annuler. Quand la ligne est vide, une case sélectionne directement un objet du show. Certaines touches comme Next ou Highlight agissent immédiatement. Store, Update, Copy, Move, Assign, Delete et Macro passent par une confirmation supplémentaire. Les éditions visent un seul objet numéroté, sauf Update qui peut être utilisé seul. Vérifier les droits et les éventuelles fenêtres de validation sur onPC.
4. **Masters** permet de choisir dans la banque visible un exécuteur déjà affecté au Grand Master sur MA2. Wing ne peut pas vérifier son affectation. Sans association, le fader et B.O. restent inactifs. B.O. demande confirmation avant de descendre l’exécuteur choisi à zéro. L’association est temporaire.

L’interface est une adaptation tactile. Elle ne reproduit ni les menus système de MA2, ni la totalité des couches et confirmations de la console. L’indication « Envoyé » indique uniquement un envoi par la tablette.

## Relais pour Windows

L’application de bureau affiche le nom du PC, son interface réseau et le code de jumelage une fois le relais prêt. Le mode **Simulation** fonctionne sans identifiants. Le mode **onPC** utilise le compte Web Remote du show. Décocher la mémorisation efface le profil enregistré dans le coffre Windows.

Le moniteur reproduit les six ou quinze faders, l’état des commandes et les encodeurs reçus. Il ne commande pas le show. Une perte de retour efface les niveaux après 800 ms. Le bouton **Tester la lecture** affiche un instantané de six faders sans ouvrir le relais. Pour changer de mode, arrêter le relais.

Le [guide xtool](Support/README.md) utilise les mêmes sources que Playgrounds. Sous Windows, la construction d’une IPA et la signature Apple sont deux étapes distinctes. Une IPA non signée ne s’installe pas directement.

## Version 0.3 · Sélections et encodeurs

Utiliser le ZIP et le relais de la **même version**. Connexion propose le clavier iPadOS et, en secours, le pavé intégré. Sur Windows, la case Mémoriser utilise le Gestionnaire d’identifiants dès le test de lecture ou le démarrage du relais. Le mot de passe MA reste sur Windows.

Après un premier retour valide, le code de jumelage reste en mémoire pendant la session. Après perte du Wi-Fi, Wing réessaie après 1, 2, 4 puis 8 secondes, en lecture seule et sans rejouer les gestes. Au retour de veille, vérifier les niveaux avant de toucher Activer. Déconnecter ou passer en démo arrête les tentatives. Si l’app a été fermée ou le relais redémarré, saisir à nouveau le code. Windows affiche séparément le dernier niveau demandé par l’iPad et le niveau lu sur onPC.

Depuis les deux surfaces, ouvrir **Sélection**. Les pages proposent 24 cases et un accès numérique. Les noms et les états dépendent des données du show. Les effets sont accessibles par numéro sur MA2, le client Web Remote local n’expose pas de grille d’effets. Les données de démonstration sont fictives. Les presets utilisent la catégorie active dans MA2 en lecture seule. Une fois les commandes activées, ouvrir une catégorie de presets sélectionne le type correspondant sur la console.

Dans **Command Wing**, tourner le bord de chaque molette ou glisser verticalement au centre. Le mode Fin envoie la résolution fine de MA2. Le relais utilise les attributs des réponses presetTypes, en privilégiant la fonction sélectionnée, avec quatre attributs visibles. L’absence de Pan et Tilt est normale sur un PAR fixe en simulation. Le choix de Position, Dimmer, Color ou d’un autre type depuis l’iPad revient à la couche Value. Un effet choisi depuis la grille ou par numéro demande la couche EffectSpeed. Le menu voisin permet de choisir la phase, les niveaux bas et haut ou une autre [couche d’encodeur MA2](https://help.malighting.com/grandMA2/en/help/key_keyword_layer.html). Le nom de couche indique la demande de Wing, sans confirmation d’un changement externe de couche. Le moteur de démonstration n’émule pas les valeurs physiques des appareils.

Pour le show, créer un utilisateur dédié dans Setup → User & Profiles Setup. Le compte Administrator intégré est refusé par Web Remote. Le droit Playback peut limiter l’accès au programmeur. Vérifier les droits nécessaires pour régler les attributs sur un show de test. Garder un réseau isolé.

## Détection du PC

Sur Windows, sélectionner la carte réseau de régie puis cliquer sur **Simulation** puis **Démarrer la simulation**. Sur l’iPad, toucher **Démo**. Wing découvre les relais actifs sur le réseau local via Bonjour (`_wing-gm2._tcp`). Un relais unique est présélectionné. Si plusieurs apparaissent, choisir le PC par son nom. Vérifier le nom puis saisir le code à huit chiffres affiché sur ce PC. Aucun identifiant ne figure dans l’annonce.

Le fader 1 « Auto PC » oscille et les autres faders renvoient les gestes vers le PC après activation. Ce test n’ouvre aucune connexion au show. Cliquer sur Arrêter avant de passer au relais réel. Si le réseau filtre le multicast ou si le relais est en version 0.1, activer **Saisir l’adresse IP**. Les deux appareils doivent pouvoir communiquer sur TCP 9072. Bonjour utilise UDP 5353. La découverte reste facultative.

## Premier essai

1. Sur iPad, décompresser `Wing-iPad.zip` dans Fichiers et ouvrir `Wing-040.swiftpm` dans Swift Playground. Lancer en paysage, en plein écran, sur iPadOS 17 ou ultérieur. Si le projet ne démarre pas, essayer `Wing-Compact.zip` puis `Wing-040-Compact.swiftpm`. Conserver l’ancienne version séparément.
2. En démo, passer de Command Wing à Fader Wing. Les six ou quinze faders se déplacent par glissement relatif. Le pavé compose une ligne locale. « Please » la valide, « Reset » efface la saisie. En démo, la commande reste affichée sans être exécutée.
3. Sur un show de test hors exploitation, ouvrir grandMA2 onPC. Dans Setup → Console → Global Settings → Remotes, choisir Login Enabled. Utiliser un utilisateur de show dédié autorisé pour Web Remote. Vérifier son accès dans un navigateur sur le PC.
4. Lancer `WingRelay.exe` sur Windows. Choisir l’adresse IPv4 de la carte reliée à l’iPad. Laisser 127.0.0.1 pour onPC sur le même PC. Entrer les identifiants du show sur le PC et cliquer sur « Tester la lecture ». Les six premières positions de la page 1 doivent apparaître. Un tiret indique un niveau indisponible.
5. Démarrer le relais. Dans Wing, toucher le bouton réseau « Démo », autoriser le réseau local, sélectionner le PC puis saisir le code affiché. Un seul client à la fois. Ne pas exposer ce port à Internet. OSC et Web Remote circulent sans chiffrement, sur un réseau de régie privé et isolé.
6. Rester en lecture seule. Choisir la même page et les mêmes exécuteurs que la Wing. Faire bouger un fader physique et vérifier le sens et la valeur sur l’iPad. La page est choisie sur la tablette indépendamment de la page physique. L’iPad suit la valeur remontée par onPC, pas la position mécanique si elle est découplée.
7. Sur un exécuteur de test sans sortie de scène, activer les commandes. Vérifier un seul fader puis un bouton à maintien. Les étiquettes des trois boutons dépendent du show. Après un changement de banque, réactiver les commandes. Une commande envoyée ne garantit pas son exécution. Contrôler le retour MA sur le PC.
8. Arrêter le relais et remettre Remotes dans son état initial. Une rupture réseau déclenche une tentative de relâchement des boutons maintenus si onPC reste accessible. En cas de coupure du PC ou d’onPC, contrôler manuellement leur état.

## Architecture et choix

- iPad ↔ PC via OSC 1.0 sur TCP, préfixe de taille sur 4 octets en ordre réseau. Les adresses /wing/hello, /wing/bank, /wing/arm, /wing/fader, /wing/key, /wing/command et /wing/ping desservent le relais. /wing/state et /wing/error renvoient une chaîne OSC. L’état est un instantané JSON. Pages et exécuteurs sont indexés à partir de zéro sur le fil. L’interface commence à 1.
- PC ↔ onPC via WebSocket local. L’adaptateur reprend le format observé dans le client Web Remote de la 3.9.63.6. Il demande les playbacks toutes les 60 ms après réception de la réponse précédente. Le débit réel reste à mesurer. La tablette interrompt la session après 800 ms sans retour en fonctionnement normal. Aucun réenvoi automatique de commande après reconnexion.
- Le Web Remote est documenté, son format WebSocket interne peut évoluer. Une connexion directe iPad → Web Remote serait possible à étudier, mais le relais isole ce format et conserve le compte MA côté PC. Le MSC sur Ethernet renvoie seulement certaines positions. Telnet sert aux commandes sans offrir directement un miroir complet des playbacks. Un plugin Lua impliquerait du code dans chaque show. Le relais actuel ne nécessite aucun plugin de show.

## Vérification au 22 décembre 2026

Le premier projet a démarré dans Swift Playground. Le fader 1 du simulateur Windows a bien bougé sur l’iPad. Un profil de test Web Remote sur onPC 3.9.63.6 a permis de lire une page réelle et de jumeler la tablette avec le relais 0.3.1. Le pilotage bidirectionnel sur matériel et les nouvelles vues de la 0.4 restent à valider.

La version 0.3 a été compilée pour iPad arm64 avec xtool 1.26 et le SDK iOS 27.1 sous Windows via WSL. L’archive IPA a été contrôlée hors appareil. L’authentification Apple a renvoyé -29004. La signature, l’installation USB et les essais sur iPad de ces nouvelles vues restent à faire. Le ZIP pour Swift Playgrounds est indépendant de cette signature.

Les 28 tests Windows incluent le jumelage sur la boucle locale, le retour de 15 faders, la reconnexion, les filtres de commandes et un essai du coffre sous Windows avec des données fictives. Les tests de protocole utilisent un serveur simulé.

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
