"""
plots.py — the book's plot setup. Every code block that draws a figure
starts with `from plots import *`; put plotting code the figures share here.
"""
from pathlib import Path

import matplotlib.pyplot as plt
import numpy as np

from pageplot import *

# ── The plots' font stack: the captions' typeface (--sans in fonts.css,
# \setsansfont in fonts.tex). Placeholder: DejaVu Sans, which comes with
# matplotlib. To use the book's own font, ship its OTF files in fonts/ and
# register them, so no installed font is needed:
#
#   FONT_FILES = sorted((Path(__file__).parent / 'fonts').glob('MySans-*.otf'))
#   FAMILY = ['My Sans']
#
# Math ($...$) uses the same font; symbols it lacks come from Computer
# Modern, which matplotlib bundles.
FONT_FILES = []
FAMILY = ['DejaVu Sans']

# ── Base font size: plot text prints at the size of the captions.
#
#   font size = caption size × sans scale / (figure width on the page / CONTENT_WIDTH)
#
# - caption size: 9pt, \footnotesize in book-preamble.tex (\captionnamefont)
# - sans scale: the scale fonts.tex applies to the sans font, to match the
#   text's x-height (Scale=MatchLowercase). It is in the LaTeX log:
#   grep 'scale =' build/<name>.log  (TeX Gyre Heros, the placeholder: 0.895)
# - figure width on the page: 150mm, the wide block (125mm text block
#   + \wideextra 25mm), which plots fill (\includegraphics width=\widewidth)
# - CONTENT_WIDTH: 9in, the width save() gives every plot
#
# Recompute it if any of these change. On the web the plots are 828px wide,
# so their text is about 16px, as are the captions (book.css).
SANS_SCALE = 0.895

register_fonts(FONT_FILES)
setup(font_size=font_size(caption_pt=9, sans_scale=SANS_SCALE, page_width_mm=150),
      family=FAMILY)
