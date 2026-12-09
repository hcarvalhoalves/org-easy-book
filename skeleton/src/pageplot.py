"""pageplot: matplotlib figures sized for the printed page.

The book's Python blocks get this module from their prologue (book.org's
#+PROPERTY line), which also calls setup_book() with the plot fonts of
book.org's #+BOOK_ keywords. A block then only draws:

    fig, ax = new_figure(figsize=(8, 5))
    ...
    fig                               # Org saves it: content CONTENT_WIDTH wide

Every figure is shown at the same width on the page. Text in the plots then
looks the same size in all of them only if each saved figure's content has
the same physical width (BookFigure.savefig() sees to it), and it matches
the captions only if the font size accounts for how much the figure is scaled on the
page (setup_book() sees to it).
"""
import dataclasses
import os
import re
import struct
import subprocess
import warnings
from functools import lru_cache, partial
from pathlib import Path

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib import font_manager
from matplotlib.figure import Figure

__all__ = ['DPI', 'CONTENT_WIDTH', 'PAD', 'setup_book', 'setup', 'register_fonts',
           'font_size', 'new_figure', 'fit_width', 'plt']

# Figures are shown up to about 1350 CSS px wide on a large screen; at 250
# DPI a 9-inch figure is 2250 px, sharp at that width on high-density displays
DPI = 250

# The width, in inches, of every saved figure's content (fit_width())
CONTENT_WIDTH = 9.0
PAD = 0.1   # savefig's pad_inches around the tight bounding box

# Font files are named relative to book.org, which is beside this module
BOOK_DIR = Path(__file__).parent

# Weight names, compound ones first (semibold before bold)
_WEIGHTS = [('extralight', 200), ('ultralight', 200), ('semibold', 600), ('demibold', 600),
            ('extrabold', 800), ('ultrabold', 800), ('thin', 100), ('light', 300),
            ('book', 400), ('regular', 400), ('roman', 400), ('medium', 500),
            ('bold', 700), ('heavy', 800), ('black', 900)]


def _face(path):
    """(weight, style) of a font file, from its name: MySans-BoldItalic.otf,
    MySans-700-Italic.otf. Some fonts declare weights matplotlib cannot tell
    apart; the names are reliable."""
    base = Path(path).stem.lower()
    style = re.split(r'[-_]', base, maxsplit=1)[-1]
    number = re.search(r'[1-9]00', style)
    weight = int(number.group()) if number else next(
        (w for word, w in _WEIGHTS if word in style), 400)
    return weight, 'italic' if 'italic' in style else 'normal'


def _upright(paths):
    """The regular face of a family's files."""
    normal = [p for p in paths if _face(p)[1] == 'normal'] or paths
    return min(normal, key=lambda p: abs(_face(p)[0] - 400))


def _x_height(path):
    """A font file's x-height, as a fraction of its em (the OS/2 table's
    sxHeight); None if the file has none."""
    with open(path, 'rb') as f:
        data = f.read()
    tables = {}
    for i in range(struct.unpack('>H', data[4:6])[0]):
        tag, _, offset, _ = struct.unpack('>4sIII', data[12 + 16 * i:28 + 16 * i])
        tables[tag] = offset
    head, os2 = tables.get(b'head'), tables.get(b'OS/2')
    if head is None or os2 is None or struct.unpack('>H', data[os2:os2 + 2])[0] < 2:
        return None
    units = struct.unpack('>H', data[head + 18:head + 20])[0]
    return struct.unpack('>h', data[os2 + 86:os2 + 88])[0] / units


@lru_cache
def _font_files(font):
    """The files of a #+BOOK_ font: files named relative to book.org, or an
    installed font by name, as matplotlib or else LuaLaTeX finds it (so the
    plots use the file print uses)."""
    if re.search(r'/|\*|\.(otf|ttf)$', font):
        files = sorted(str(p) for p in BOOK_DIR.glob(font))
        if not files:
            raise FileNotFoundError(f'No font files match {font} (relative to {BOOK_DIR})')
        return tuple(files)
    try:
        return (font_manager.findfont(font, fallback_to_default=False),)
    except ValueError:
        pass
    try:
        out = subprocess.run(['luaotfload-tool', f'--find={font}'],
                             capture_output=True, text=True).stdout
        found = re.search(r'Resolved file name "(.+)"', out)
        if found:
            return (found.group(1),)
    except FileNotFoundError:
        pass
    raise FileNotFoundError(f'Font not found: {font}')


# The plots' sans font files, for the PGF's LaTeX: set by setup_book()
_BOOK = {}


def setup_book(serif=None, sans=None, caption_pt=9, page_width_mm=150):
    """Plot text in the book's sans, printed at the size of the captions.

    SERIF and SANS are the plot fonts of book.org's #+BOOK_ keywords: a font
    name, or font files relative to book.org. Without SANS, matplotlib's
    DejaVu Sans. In print, the sans is scaled to match the serif's x-height
    (fontspec's Scale=MatchLowercase), and so are the plots:

        font size = caption size × sans scale / (figure width on page / CONTENT_WIDTH)

    - caption size: 9pt, \\footnotesize in book-preamble.tex (\\captionnamefont)
    - sans scale: the serif's x-height over the sans's, from the font files
    - figure width on the page: 150mm, the wide block (125mm text block
      + \\wideextra 25mm), which plots fill
    - CONTENT_WIDTH: 9in, the width every plot is saved at
    """
    family, scale = ['DejaVu Sans'], 1.0
    if sans:
        files = _font_files(sans)
        if files[0] not in {f.fname for f in font_manager.fontManager.ttflist}:
            register_fonts(files)   # not an installed font matplotlib knows
        family = [font_manager.get_font(_upright(files)).family_name]
        if serif:
            serif_x = _x_height(_upright(_font_files(serif)))
            sans_x = _x_height(_upright(files))
            if serif_x and sans_x:
                scale = serif_x / sans_x
            else:
                warnings.warn('No x-height in the font files: plot text unscaled')
    setup(font_size=font_size(caption_pt, scale, page_width_mm), family=family)
    _BOOK['sans_files'] = _font_files(sans) if sans else None


def font_size(caption_pt, sans_scale, page_width_mm, content_width_in=CONTENT_WIDTH):
    """The plot font size (pt) at which plot text prints at the caption size.

        font size = caption size × sans scale / (figure width on page / content width)

    9pt captions, a sans scaled 0.9075 and 150mm figures give 12.45pt.
    """
    return caption_pt * sans_scale / (page_width_mm / 25.4 / content_width_in)


def register_fonts(paths):
    """Add font files to matplotlib, weight and style taken from the file
    names. Faces of the same family already known to matplotlib are
    replaced."""
    entries = []
    for path in paths:
        path = os.fspath(path)
        entry = font_manager.ttfFontProperty(font_manager.get_font(path))
        weight, style = _face(path)
        entries.append(dataclasses.replace(entry, weight=weight, style=style))
    families = {e.name for e in entries}
    fm = font_manager.fontManager
    fm.ttflist = [f for f in fm.ttflist if f.name not in families] + entries
    cached = getattr(font_manager.FontManager, '_findfont_cached', None)
    if cached is not None:
        cached.cache_clear()   # forget fonts already looked up


def setup(font_size, family, math=True, math_fallback='cm'):
    """Set matplotlib's base font size and family. Titles stay at the base
    size; 'small', 'large' etc. scale from it. With math, $...$ text uses the
    same family (its first face). Symbols that face lacks come from
    MATH_FALLBACK, matplotlib's bundled 'cm' or 'stix', or from nowhere with
    None: then they show as missing glyphs, and matplotlib warns."""
    params = {
        'font.size': font_size,
        'axes.titlesize': 'medium',
        'figure.titlesize': 'medium',
        'font.family': list(family),
    }
    if math:
        params.update({
            'mathtext.fontset': 'custom',
            'mathtext.rm': family[0],
            'mathtext.it': f'{family[0]}:italic',
            'mathtext.bf': f'{family[0]}:bold',
            'mathtext.fallback': math_fallback,
        })
    plt.rcParams.update(params)


class BookFigure(Figure):
    """A figure a code block returns: Org saves it to the block's result file,
    x.webp, which Emacs shows and the web publishes; savefig() also writes
    x.pgf beside it, which the printed book typesets, its text in the book's
    \\figurefont. Both at the same content width (fit_width())."""

    width = CONTENT_WIDTH

    def savefig(self, fname, **kwargs):
        if not str(fname).endswith('.webp'):
            return super().savefig(fname, **kwargs)
        fit_width(self, self.width)
        options = dict(bbox_inches='tight', pad_inches=PAD, facecolor='white')
        super().savefig(fname, **options)
        pgf = Path(fname).with_suffix('.pgf')
        # In the PGF, text is LaTeX: escape what plain text may hold
        # ponytail: & and # only; _ { } ~ \\ outside $...$ would break too
        texts = {t: t.get_text() for t in self.findobj(matplotlib.text.Text)}
        for t, text in texts.items():
            t.set_text(text.replace('&', r'\&').replace('#', r'\#'))
        try:
            # Its text measured with the plots' sans, unscaled, as
            # \\figurefont sets it in print
            with matplotlib.rc_context({'pgf.texsystem': 'lualatex', 'pgf.rcfonts': False,
                                        'pgf.preamble': _pgf_preamble()}):
                super().savefig(pgf, backend='pgf', **options)
        finally:
            for t, text in texts.items():
                t.set_text(text)
        # Self-contained: the book's \\figurefont (unscaled plot sans), if
        # defined, and the \\mathdefault matplotlib's text calls
        pgf.write_text('\\begingroup\\providecommand\\mathdefault[1]{#1}'
                       '\\csname figurefont\\endcsname%\n'
                       + pgf.read_text() + '\\endgroup%\n')
        plt.close(self)


def _pgf_preamble():
    """LaTeX's main font for measuring the PGF's text: the plots' sans."""
    files = _BOOK.get('sans_files')
    if not files:
        return ''
    face = lambda weight, style: next(
        (Path(f).name for f in files if _face(f) == (weight, style)), None)
    upright = Path(_upright(files))
    options = [f'Path={upright.parent}/'] + [
        f'{key}={name}' for key, name in [('BoldFont', face(700, 'normal')),
                                          ('ItalicFont', face(400, 'italic')),
                                          ('BoldItalicFont', face(700, 'italic'))] if name]
    return '\\usepackage{fontspec}\n\\setmainfont{%s}[%s]' % (upright.name, ', '.join(options))


# Every pyplot figure is a BookFigure, plt.subplots()'s too (it calls
# pyplot's figure())
plt.figure = partial(plt.figure, FigureClass=BookFigure)


def new_figure(figsize=(8, 8), dpi=DPI, width=CONTENT_WIDTH):
    """A figure and its axes, on white. A block that returns the figure gets
    it saved as WebP and PGF, at WIDTH inches of content: a narrower
    width gives a smaller plot with the same text size, if the page shows it at
    width / CONTENT_WIDTH of the full width (6.3 in → 70%)."""
    fig, ax = plt.subplots(figsize=figsize, dpi=dpi)
    fig.width = width
    fig.patch.set_facecolor('white')
    ax.set_facecolor('white')
    return fig, ax


def fit_width(fig, width=CONTENT_WIDTH):
    """Rescale the figure (not its fonts) until its cropped content, padding
    included, is WIDTH inches wide."""
    for _ in range(6):
        fig.canvas.draw()
        content = fig.get_tightbbox(fig.canvas.get_renderer()).width + 2 * PAD
        k = width / content
        if abs(k - 1) < 0.005:
            break
        w, h = fig.get_size_inches()
        fig.set_size_inches(w * k, h * k)

