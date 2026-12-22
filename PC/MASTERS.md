# Wing Relay 0.5.2 alpha 2 · Assign

Cette préversion Windows conserve la compatibilité avec les clients précédents. La nouvelle interface d’affectation nécessite un client qui reconnaît la capacité « assignVersion » de la réponse OSC. Le relais ne modifie aucun objet au démarrage ou lors de la consultation des groupes.

## Familles de commandes

- Les [objets](https://help.malighting.com/grandMA2/en/help/key_exec_what_are.html) sont Sequence, Group, SpecialMaster, Effect, Macro et Timer. Un Group Master référence le numéro d’un groupe du show.
- Pour affecter un [Special Master](https://help.malighting.com/grandMA2/en/help/key_adv_exec_spec_master.html), la sélection utilise les [plages MA2](https://help.malighting.com/grandMA2/en/help/release_notes/key_rn_v2_9.html) Default 1.1–1.11, Grand 2.1–2.6, Speed 3.1–3.16, Rate 4.1–4.15 et Playback 5.1–5.50. [Rate 16 a été retiré](https://help.malighting.com/grandMA2/en/help/release_notes/key_rn_v3_2.html).
- Les [fonctions](https://help.malighting.com/grandMA2/en/help/key_exec_assign.html) ciblent un bouton précis ou le fader. Leur disponibilité dépend de l’objet et de ses droits.
- Les [options de l’exécuteur](https://help.malighting.com/grandMA2/en/help/key_keyword_executor.html) permettent de lier une séquence existante à un master partagé de vitesse, de taux ou de lecture. Zéro retire ce lien.

## Retour et vérification

Le message /wing/assign contient un numéro de requête croissant et une commande contrôlée par le relais. Une seule commande complète est acceptée pour un exécuteur de la banque courante avec données fraîches et commandes activées. Le champ assignmentReceipt indique si le relais a transmis cette commande au Web Remote. Cette information ne garantit pas son exécution sur le show. Contrôler le retour MA2 et les éventuelles confirmations sur la console. L’ouverture des menus internes de la console et le chargement de leur contenu ne sont pas fournis par ce protocole.

Tests sur le Web Remote simulé, y compris les refus, doublons et dépassements de plage. Les affectations restent à valider sur un show de test hors exploitation.

## Maintien de la liaison · alpha 3

Le relais publie un numéro de reprise dans controlEpoch. Les clients compatibles le renvoient comme deuxième entier lors de l’activation. Après 1,4 seconde sans trame de leur part, Wing Relay libère les touches, suspend les écritures et change ce numéro. L’activation issue d’un ancien retour ne peut plus autoriser un geste retardé. Le relais conserve la lecture de la trame en cours jusqu’à huit secondes de silence au total. Les anciens clients actifs gardent leur délai de sécurité de deux secondes. Un diagnostic du Mac associé indique les nombres de sessions et de retards constatés sur le relais, sans contenu de show.

Les lectures régulières de playback vérifient la réponse d’onPC. Une réponse de la mauvaise page est écartée. Une lecture expirée est retentée une fois sans nouvel envoi de commande utilisateur. Le contrôle de présence repose sur ces retours, sans imposer une réponse supplémentaire au ping WebSocket. Un arrêt d’onPC coupe toujours les possibilités de pilotage.
