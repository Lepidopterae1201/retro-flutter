# Phalène Music

<img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png" alt="Icône : un papillon de nuit" width="160">

Un lecteur de musique locale pour Android et iOS, écrit en Flutter. Il s'inspire de
[Retro Music](https://github.com/RetroMusicPlayer/RetroMusicPlayer), dont il est
une réécriture sans code commun, et de ma version personnelle de celle-ci. Interface en
français et en anglais. Version actuelle : **1.2.0**
([notes de version](RELEASE_NOTES.md)).

## En images

<table>
  <tr>
    <td align="center" width="33%"><img src="docs/screenshots/player.png" alt="Le lecteur" width="220"><br><b>Lecteur</b><br>aléatoire et répétition conservés, Cast, minuteur, vitesse, paroles, favoris, tags et file d'attente</td>
    <td align="center" width="33%"><img src="docs/screenshots/playlists.png" alt="Les playlists" width="220"><br><b>Playlists</b><br>favoris, listes automatiques (récents, plus écoutés, jamais écoutés, écoutés récemment), playlists intelligentes à règles, import M3U</td>
    <td align="center" width="33%"><img src="docs/screenshots/statistics.png" alt="Les statistiques" width="220"><br><b>Statistiques</b><br>historique, série de jours, heures d'écoute, classements, récap de l'année</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/sleep-timer.png" alt="Le minuteur" width="220"><br><b>Minuteur</b><br>arrêt progressif, ou à la fin du titre en cours</td>
    <td align="center"><img src="docs/screenshots/settings.png" alt="Les réglages de lecture" width="220"><br><b>Réglages</b><br>fondu enchaîné, silences ignorés, normalisation du volume, reprise à la connexion</td>
    <td align="center"><img src="docs/screenshots/radio.png" alt="Les radios" width="220"><br><b>Radio</b><br>recherche de stations en ligne et radios favorites</td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/jam.png" alt="Un Jam" width="220"><br><b>Jam</b><br>écoute partagée : les invités rejoignent par QR code depuis leur navigateur, proposent des titres, votent et discutent</td>
    <td align="center"><img src="docs/screenshots/podcast.png" alt="Un podcast" width="220"><br><b>Podcasts</b><br>abonnement RSS, téléchargement des épisodes à la main ou automatique</td>
    <td></td>
  </tr>
</table>

Les captures viennent d'un Galaxy S23 (le Jam est terminé, son QR code n'est plus valable). Les pochettes de ma bibliothèque n'y
figurent pas, car elles appartiennent à leurs auteurs.

## Fonctions

- **Bibliothèque** : titres, albums, artistes (plusieurs par titre), dossiers,
  recherche (titres, tags, commentaires, marqueurs) avec historique, exclusions,
  sélection multiple, tri de chaque page mémorisé.
- **Lecture** : file d'attente, aléatoire et répétition conservés, contrôles du
  système, écran éteint.
  - fondu enchaîné réglable, silences de début et de fin ignorés ;
  - minuteur d'arrêt (progressif ou à la fin du titre) ;
  - égaliseur et volume en plus (Android) ;
  - reprise automatique à la connexion d'un casque ou de la voiture.
  - normalisation du volume, recherche vocale dans la voiture, enregistrement de
    la file d'attente en playlist ;
- **Playlists** : favoris (cœur), playlists automatiques (récemment ajoutés, les
  plus écoutés, jamais écoutés), playlists intelligentes à règles (tags, artiste,
  genre, années, écoutes, date d'ajout), tri, import et export M3U.
- **Annotations** : tags, commentaires, marqueurs (recherche et reprise de la
  lecture à un marqueur), statistiques d'écoute et **récap de l'année**
  (à partir du 15 décembre, partageable en image). Historique des écoutes, séries de jours, heures de la journée.
- **Fichiers** : modification des informations et des pochettes (MP3, M4A),
  découpe audio, détection des doublons, des pochettes et des tags manquants.
- **Paroles** : en ligne (LRCLIB), écrites ou collées, avec décalage réglable par
  titre.
- **En ligne, à la demande** : pochettes et informations (MusicBrainz, Cover Art
  Archive), images d'artistes (Deezer, désactivé par défaut).
- **Radios**, livres audio et podcasts avec chapitres, position et vitesse.
  **Abonnement aux podcasts** (RSS) avec téléchargement automatique des derniers
  épisodes.
- **Jam** : le téléphone héberge une écoute partagée. Les invités rejoignent
  depuis leur navigateur (QR code), proposent des morceaux, votent, discutent. On
  peut partir de n'importe quelle playlist, des favoris ou de toute la musique,
  sur le même réseau ou par Tailscale.
- **Télé** : écran dédié au Jam et Google Cast (Android).
- **Android** : widget d'accueil, parcours de la bibliothèque dans Android Auto.
- **Sauvegarde** de ses données dans un fichier `.rmbak`, tris et réglages
  compris.
  **Sauvegarde automatique** hebdomadaire dans le dossier de son choix.

## Installer

Les fichiers sont dans les
[versions publiées](https://github.com/Lepidopterae1201/retro-flutter/releases).

- **Android** : ouvrir l'APK.
- **iPhone** (iOS 14 ou plus) : l'IPA n'est pas signée. L'installer avec
  AltStore ou Sideloadly et son propre identifiant Apple ; avec un compte
  gratuit, à renouveler tous les sept jours. La version iPhone est encore peu
  essayée. L'égaliseur, le widget et Android Auto n'existent pas sur iPhone.

La sauvegarde ne contient pas la musique. Désinstaller l'application efface les
fichiers rangés dans son dossier.

## Vie privée

Pas de compte, de publicité ni de mesure d'audience. Voir
[PRIVACY.md](PRIVACY.md) pour ce qui quitte le téléphone et quand.

## Développer

Avec Flutter 3.41.9 :

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

## Publier une version

1. Augmenter `version` dans `pubspec.yaml` (le numéro après le `+` doit toujours
   grandir : c'est le `versionCode` d'Android).
2. Mettre à jour `RELEASE_NOTES.md`.
3. Pousser une étiquette `vX.Y.Z` : GitHub prépare un brouillon de version avec
   l'IPA.
4. Construire l'APK (`flutter build apk --release`) sur la machine qui détient la
   clé de signature, l'ajouter au brouillon avec les notes de version, puis
   publier.

La signature est décrite dans `android/key.properties` (hors du dépôt) :
`storeFile`, `storePassword`, `keyAlias`, `keyPassword`. Sans ce fichier, l'APK
est signé avec la clé de débogage et ne doit pas être publié.

## Licence

[GPL v3](LICENSE), copyright (C) 2026 Lepidopterae1201. Les licences des
logiciels utilisés sont dans [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)
et dans l'application (Réglages, À propos, Licences).

Le projet a commencé comme adaptation de Retro Music Player (GPL v3). La version
Flutter est une réécriture : une comparaison avec l'original (fichiers, images,
textes, lignes de code) n'a trouvé aucune reprise. L'original reste cité comme
inspiration. La prise en charge de Cast s'appuie sur Google Play Services, qui
ne sont pas du logiciel libre.
