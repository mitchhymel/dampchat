# Notification sounds

The sounds offered in Settings > Notifications > Sound. Each is a mono
16-bit 44.1 kHz WAV here (iOS, Windows, Linux, web) and an Ogg Vorbis copy in
`android/app/src/main/res/raw/notif_<name>.ogg` (Android notification
channels can only play app resources).

| File | Name in the app | Source | Author | License |
| --- | --- | --- | --- | --- |
| droplet.wav | Droplet | Made for dampchat (`tool/sounds/synthesize.py`) | dampchat | CC0 1.0 |
| ping.wav | Ping | Made for dampchat (`tool/sounds/synthesize.py`) | dampchat | CC0 1.0 |
| pop.wav | Pop | Made for dampchat (`tool/sounds/synthesize.py`) | dampchat | CC0 1.0 |
| ocean_message.wav | Ocean Message | KDE Ocean sound theme, `message-new-instant.oga` | Guilherme Marçal Silva | CC BY-SA 4.0 |
| ocean_mail.wav | Ocean Mail | KDE Ocean sound theme, `message-new-email.oga` | Guilherme Marçal Silva | CC BY-SA 4.0 |
| ocean_success.wav | Ocean Success | KDE Ocean sound theme, `completion-success.oga` | Guilherme Marçal Silva | CC BY-SA 4.0 |
| ocean_bell.wav | Ocean Bell | KDE Ocean sound theme, `bell-window-system.oga` | Guilherme Marçal Silva | CC BY-SA 4.0 |
| ocean_info.wav | Ocean Info | KDE Ocean sound theme, `dialog-information.oga` | Guilherme Marçal Silva | CC BY-SA 4.0 |
| oxygen_message.wav | Oxygen Message | KDE Oxygen sounds, `message-new-instant.ogg` | Nuno Filipe Povoa | LGPL-3.0-or-later |
| oxygen_highlight.wav | Oxygen Highlight | KDE Oxygen sounds, `message-highlight.ogg` | Nuno Filipe Povoa | LGPL-3.0-or-later |
| oxygen_contact.wav | Oxygen Contact | KDE Oxygen sounds, `message-contact-in.ogg` | Nuno Filipe Povoa | LGPL-3.0-or-later |
| oxygen_mail.wav | Oxygen Mail | KDE Oxygen sounds, `message-new-email.ogg` | Nuno Filipe Povoa | LGPL-3.0-or-later |

Sources:

- KDE Ocean sound theme: https://invent.kde.org/plasma/ocean-sound-theme
  (mirror https://github.com/KDE/ocean-sound-theme). License text:
  `licenses/CC-BY-SA-4.0.txt`.
- KDE Oxygen sounds: https://invent.kde.org/plasma/oxygen-sounds (mirror
  https://github.com/KDE/oxygen-sounds). License text:
  `licenses/LGPL-3.0-or-later.txt`.

Changes made: converted to mono WAV / Ogg and trailing silence trimmed
(`ffmpeg -ac 1 -ar 44100 -af silenceremove=stop_periods=-1:stop_duration=0.3:stop_threshold=-60dB`).
These converted files are under the same license as their originals.

Finding more: https://freesound.org has a large searchable library; filter
by the "Creative Commons 0" license for sounds anyone can use without
credit. Any short WAV, MP3, OGG or M4A can also be uploaded in the app as
your own sound.

# Call sounds (`call/`)

Reaction and raised hand sounds in calls, the same ones Element Call plays,
so both apps sound alike. Copied as MP3 from
https://github.com/element-hq/element-call (`src/sound/`), whose
`src/sound/LICENCE.md` says:

| Files | Source | License |
| --- | --- | --- |
| raise_hand, cat, clap, crickets, dog, generic, lightbulb, party, bell | Pixabay, licensed by Element | Pixabay Content License (https://pixabay.com/service/license-summary/) |
| rock, wave, baduntss, deer | Made by Element for Element Call | AGPL-3.0 (Element Call's license, same as dampchat's) |

Reactions without a sound of their own (👍, 👎, 👌, 🥰, 😄, 😵‍💫) play
`generic.mp3`, as in Element Call.
