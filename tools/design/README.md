# Teum app icon

Seven slim black hands share the center of a complete black ring on a white field.
Their 15° spacing
comes from the [2lab-ai GitHub avatar](https://github.com/2lab-ai.png?size=512).
The hands run from six to nine o’clock. Their flat tips stop 44 px inside
the ring on the 1024 px master.

Run `python3.14 tools/design/teum-icon.py` from the repository root with
Pillow installed (tested with 12.3.0). The script draws the mark locally.
It reads the 13 unique PNG sizes from the iOS app icon catalog. macOS uses
the 1024 px PNG. Android and Linux share the 180 px JPEG. The desktop menu
uses the same geometry on a transparent background in `desktop/ui/teum-mark.svg`.

The reference avatar has SHA-256
`15cc0bfbd31c34f1a8417d13f68005744aa4d734e4760a6e20288ef1515972a9`.
