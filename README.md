# Phalène Music

<img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png" alt="Icône : un papillon de nuit" width="160">

Un lecteur de musique locale pour Android et iOS, écrit en Flutter. Il reprend
la version personnelle de
[Retro Music](https://github.com/Lepidopterae1201/retro-perso). Interface en
français et en anglais.

## Fonctions

- **Bibliothèque** : titres, albums, artistes (plusieurs par titre), dossiers,
  recherche avec historique, exclusions, sélection multiple.
- **Lecture** : file d'attente, aléatoire, répétition, contrôles du système,
  écran éteint.
- **Playlists** : tri, import et export M3U, plusieurs playlists ouvertes.
- **Annotations** : tags, commentaires, marqueurs, statistiques d'écoute.
- **Fichiers** : modification des informations et des pochettes (MP3, M4A),
  découpe audio.
- **En ligne, à la demande** : paroles (LRCLIB), pochettes et informations
  (MusicBrainz, Cover Art Archive), images d'artistes (Deezer).
- **Radios**, livres audio et podcasts avec chapitres, position et vitesse.
- **Jam** : le téléphone héberge une écoute partagée. Les invités rejoignent
  depuis leur navigateur (QR code), proposent des morceaux, votent, discutent.
- **Télé** : écran dédié au Jam et Google Cast (Android).
- **Sauvegarde** de ses données dans un fichier `.rmbak`.

## Installer

Les fichiers sont dans les
[versions publiées](https://github.com/Lepidopterae1201/retro-flutter/releases).

- **Android** : ouvrir l'APK.
- **iPhone** (iOS 14 ou plus) : l'IPA n'est pas signée. L'installer avec
  AltStore ou Sideloadly et son propre identifiant Apple ; avec un compte
  gratuit, à renouveler tous les sept jours. La version iPhone est encore peu
  essayée.

La sauvegarde ne contient pas la musique. Désinstaller l'application efface les
fichiers rangés dans son dossier.

## Développer

Avec Flutter 3.41.9 :

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

## Publier une version

1. Augmenter `version` dans `pubspec.yaml`.
2. Pousser une étiquette `vX.Y.Z` : GitHub prépare un brouillon de version avec
   l'IPA.
3. Construire l'APK (`flutter build apk`) sur la machine qui détient la clé de
   signature, l'ajouter au brouillon, puis publier.

La signature est décrite dans `android/key.properties` (hors du dépôt) :
`storeFile`, `storePassword`, `keyAlias`, `keyPassword`. Sans ce fichier, l'APK
est signé avec la clé de débogage et ne doit pas être publié.

## Licence

[GPL v3](LICENSE).
