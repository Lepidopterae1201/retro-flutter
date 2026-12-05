# Phalène Music

Réécriture en Flutter, pour Android et iOS, de la version personnelle de
[Retro Music](https://github.com/Lepidopterae1201/retro-perso). Interface en
français et en anglais.

État : étapes 0 (à valider sur iPhone), 1 à 7 ; étape 8 (finitions) en cours.

## Installer

- **Android** : ouvrir l'APK de la dernière version publiée.
- **iPhone** : l'IPA n'est pas signée. L'installer avec AltStore ou Sideloadly et
  son propre identifiant Apple ; avec un compte gratuit, à renouveler tous les
  sept jours.

## Publier une version

1. Augmenter `version` dans `pubspec.yaml`.
2. Pousser une étiquette `vX.Y.Z` : GitHub prépare un brouillon de version avec
   l'IPA.
3. Construire l'APK (`flutter build apk`) sur la machine qui détient la clé de
   signature, l'ajouter au brouillon, puis publier.

Licence : GPL v3.
