# Bundled emoji font

`assets/fonts/NotoColorEmoji.ttf` is Google's Noto Color Emoji, converted by
`colr1_to_colr0.py` from Google's vector (COLRv1) build to the older layered
vector format (COLRv0, flat colors, the format Segoe UI Emoji uses).

Why: Flutter draws fonts through DirectWrite on Windows, and Windows 10's
DirectWrite draws COLRv1 and SVG emoji blank. Google's bitmap (CBDT) build
works everywhere but has one 109 ppem picture per emoji, which looks soft
next to text. COLRv0 is vector, so it is sharp at every size, and Windows 10
and 11, Android and Linux all draw it. The cost: each gradient becomes its
average color, and SOFT_LIGHT shading overlays are dropped, so emoji look a
little flatter than Google's. Where Noto draws a group of layers at partial
opacity (an unbounded solid backdrop with SRC_IN, used for shadows on about
30 emoji such as 💻 ⚠️ 👓 📦), the layers get that alpha and the backdrop is
not drawn. The script stops if any layer comes out much larger than the em
square, since that would paint a box behind the emoji.

COLRv0 allows at most 65,535 layers in the whole font. The script merges
same-colored layers where the stacking order allows; Noto 2.055 comes to
about 62,600. If a future Noto goes over, the script stops with an error.

## Updating (about once a year, after a new Emoji release)

Needs Python 3 with `pip install fonttools skia-pathops`. Takes under a minute.

1. Find the current vector font in Google Fonts' CSS (the `.ttf` URL),
   download it as `gf.ttf`, and strip its SVG table:

   ```
   curl -s "https://fonts.googleapis.com/css2?family=Noto+Color+Emoji"
   ```

   ```
   python3 -c "from fontTools.ttLib import TTFont; f=TTFont('gf.ttf'); del f['SVG ']; f.save('colr.ttf')"
   ```

2. Convert:

   ```
   python3 -I tool/emoji_font/colr1_to_colr0.py colr.ttf assets/fonts/NotoColorEmoji.ttf
   ```

3. Update the version line in `assets/fonts/NotoColorEmoji-OFL.txt`, raise
   the Emoji version cap in `unicodeSections()` (lib/messages/emoji_picker.dart),
   and bump `unicode_emojis` in pubspec.yaml if a newer release has the new
   emoji.
