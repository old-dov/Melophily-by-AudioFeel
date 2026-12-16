# Changelog

## [2.6.1] - 2026-12-16

### Corrections
- **Playlist plus lisible en plein écran** : la barre du bas avait une hauteur fixe de 220 px, qui ne laissait qu'environ trois titres visibles. La colonne playlist grandit maintenant avec la fenêtre (45 % de la hauteur, entre 220 et 520 px) ; le panneau central et les commandes gardent leur hauteur et la pochette reste visible au-dessus. Playlist fermée, le volet de réouverture ne dépasse plus de la barre.

## [2.6.0] - 2026-12-16

### Nouveautés
- **Plusieurs playlists nommées** : un sélecteur en haut du panneau ouvre une playlist, « + PL » en crée une, et celle qui est ouverte peut être renommée ou supprimée (jamais la dernière). Ajouter des fichiers ne vide plus la liste en cours.
- **Clic droit sur un titre** : l'ajouter à une autre playlist ou à une nouvelle, ou le retirer de celle-ci. L'ajout copie le titre et ne touche pas à la lecture.
- La playlist que chaque installation possède déjà devient « Playlist 1 » et garde sa clé de stockage : rien n'est copié ni perdu, et une ancienne version la relit.

### Corrections
- **Plantage à l'ajout d'un dossier** (code `0xc0000005`, observé le 15/12) : `file_picker` passe en 9.0.1, dont le sélecteur de dossier tourne dans son propre isolate. À confirmer à l'usage : le plantage n'est pas prouvé corrigé.
- Retirer un titre situé avant celui qui joue ne relance plus la musique.
- Le bloc d'accueil d'une playlist vide ne déborde plus.

### Remarque
- Ouvrir une autre playlist arrête la lecture, comme le fait vider la liste.
- « OUVRIR PL » et « SAUVER PL » restent inactifs.

## [2.5.1] - 2026-11-24

### Nouveautés
- **Glisser-déposer** : on peut déposer des fichiers ou un dossier sur la fenêtre pour les ajouter, sans passer par le dialogue de choix de dossier de Windows (qui plante sur certaines sessions, par exemple Windows To Go).

### Corrections
- **Le lecteur ne s'ouvrait plus, sans message** : l'application réserve un port local pour empêcher un second lancement, et Windows peut interdire ce port après un redémarrage (plages réservées par Hyper-V, WSL ou Docker). Elle se croyait alors déjà ouverte et quittait en laissant un processus invisible. Elle vérifie maintenant qui occupe le port et essaie d'autres ports.
- **Le morceau « À suivre » ne change plus sans cesse** en lecture aléatoire : il est choisi une fois et reste affiché (lecteur et télécommande) jusqu'à ce que la lecture avance.
- **Plantage à l'ajout d'un gros dossier** (observé sur une session Windows To Go avec environ 2 800 morceaux) : la lecture des tags passait par un plugin natif qui bloquait la fenêtre puis pouvait faire planter l'application. Les tags sont maintenant lus en Dart pur, hors du fil de l'interface, par lots.
- Le parcours du dossier est asynchrone et ignore les sous-dossiers illisibles au lieu d'échouer.
- Pendant un import, les boutons d'ajout affichent la progression (`1240/2800`) et la liste se remplit au fur et à mesure.

### Remarque
- Les fichiers `.aac` bruts (sans conteneur) n'ont pas de tags lisibles : ils sont affichés avec leur nom de fichier.

## [2.5.0] - 2026-11-19

### Disponibilité
- Melophily est disponible sur le Microsoft Store.
- Le dossier d'installation par défaut devient `Melophily` ; les installations existantes gardent leur dossier.

### Changement de nom
- **OnlyAudio devient Melophily** (« l'amour de la musique »). L'ancien nom était trop proche d'ONLYOFFICE, la suite bureautique.
- Renommage de ce que l'on voit : titres de fenêtre, textes de l'interface, raccourcis et textes de l'installateur, propriétés des exécutables Windows, nom de l'application Android (« Melophily Remote »), documentation.
- Fichiers téléchargeables renommés (`Melophily_Setup.exe`, `Melophily_Remote.apk`, `Melophily-macOS.zip`, `Melophily-Linux-x86_64-…`) et dépôt renommé `Melophily-by-AudioFeel` (l'ancienne adresse redirige automatiquement).
- Inchangés volontairement : identifiants techniques (paquets, identifiant Android, identifiant de l'installateur) et nom de reconnaissance entre le bureau et la télécommande, afin que les installations existantes continuent de se mettre à jour et de se retrouver.
- La télécommande reconnaît désormais un bureau qui s'annonce sous l'un ou l'autre nom.

## [2.5.0-beta.1] - 2026-10-05

### Nouveautés
- Commandes multimédias Bluetooth et touches de casque sur le lecteur desktop
- Intégration SMTC sous Windows, MPRIS sous Linux et centre de contrôle sous macOS
- Synchronisation du titre, de l'artiste, de l'album, de la durée, de la position et de l'état lecture/pause
- Commandes système : lecture, pause, piste précédente, piste suivante et seek

## [2.0.0] - 2026-04-12

### Nouveautés
- **Télécommande Android** — Nouvelle application mobile pour contrôler OnlyAudio depuis votre téléphone
  - Connexion automatique par scan réseau ou saisie manuelle de l'IP
  - Contrôles complets : lecture/pause, précédent/suivant, volume, shuffle, repeat
  - Barre de progression avec seek
  - Affichage de la pochette, titre, artiste et album en temps réel
  - Notification média Android avec contrôles dans la barre de notifications
  - Navigation dans la playlist avec recherche
  - Sauvegarde de la dernière connexion

### Améliorations
- **Installateur** — Détection et désinstallation automatique de la version précédente lors de la mise à jour
- **Serveur distant** — API Flask intégrée au player desktop (port 5000) pour la communication avec la télécommande

### Technique
- Application Android développée en Flutter/Dart
- Communication HTTP temps réel entre mobile et desktop
- Compatible Android 5.0+ (API 21+)
- Compatible Xiaomi/MIUI et autres surcouches constructeur

## [1.0.0] - 2026

### Première release
- Lecteur audio desktop Windows (Python/Kivy)
- Lecture MP3/FLAC/WAV/OGG/M4A
- Affichage des métadonnées et pochettes d'album
- Playlist avec shuffle et repeat
- Interface sombre moderne
- Installateur Windows
