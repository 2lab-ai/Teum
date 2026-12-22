# Teum app icon

A complete black ring on a white field, with the spokes and solid hub of the
[2lab-ai GitHub avatar](https://github.com/2lab-ai.png?size=512) inside it.
Six to nine o’clock stays empty. The hands at 12, 3, 6 and 9 are longer than
the other spokes and stop before the ring.

There are two drawings. `LARGE` has a spoke every 15°. `SMALL` has one every
30° with thicker lines and is used at 40 px and below, in the Mac menu bar and
on the Island, where the full set turns into a grey patch.

Run `python3 tools/design/teum-icon.py` from the repository root with Pillow
installed, then `python3 tools/design/test-teum-icon.py`. The script reads the
13 unique PNG sizes from the iOS app icon catalog. macOS packages the 1024 px
PNG, and the 40 px PNG for its 16 and 32 px slots. Android and Linux share the
180 px JPEG. `desktop/ui/teum-mark.svg` is the small drawing on a transparent
background.

The reference avatar has SHA-256
`15cc0bfbd31c34f1a8417d13f68005744aa4d734e4760a6e20288ef1515972a9`.
