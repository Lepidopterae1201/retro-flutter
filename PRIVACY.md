# Privacy / Confidentialité

**Phalène Music** has no account, no advertising and no analytics. Your music,
tags, comments, markers, statistics, playlists and settings stay on your device.
They leave it only in a backup file that you save yourself.

## When the application uses the Internet

Everything below is optional and only happens when you use the feature.

| Feature | Service | What is sent |
| --- | --- | --- |
| Online radio | radio-browser.info, then the station's own stream | Your search; your IP address reaches the station when you listen |
| Lyrics search | lrclib.net | Title, artist and length of the song |
| Tag and cover completion | musicbrainz.org, coverartarchive.org | Title, artist and album of the song |
| Artist pictures (off by default) | api.deezer.com | Names of the artists |
| Jam | Your own phone | A small local server; guests join on the same network or through Tailscale. Nothing goes through our servers, there are none |
| Cast | Your Google Cast device | The music being played, over your local network |

Requests to MusicBrainz carry the address of the project's repository, as their
rules ask. No other identifier is sent.

## Permissions

- Audio files (Android): to read your music.
- Notifications and foreground service: to keep playing with the screen off.
- Local network (iOS): for Jam and Cast.

## Contact

Open an issue on https://github.com/Lepidopterae1201/retro-flutter.

---

**Phalène Music** n'a ni compte, ni publicité, ni mesure d'audience. Ta musique,
tes tags, commentaires, marqueurs, statistiques, playlists et réglages restent
sur ton appareil. Ils n'en sortent que dans une sauvegarde que tu enregistres
toi-même.

Internet n'est utilisé que si tu emploies la fonction concernée (radio, paroles,
MusicBrainz, images d'artistes), comme détaillé dans le tableau ci-dessus. Le
Jam passe par ton téléphone, jamais par un serveur du projet : il n'y en a pas.
