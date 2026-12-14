# SPDX-License-Identifier: GPL-2.0-or-later
"""The small SVG drawing kit that the README's figures share."""
from html import escape

WIDTH = 880
SANS = "-apple-system,BlinkMacSystemFont,'Segoe UI','Noto Sans',Helvetica,Arial,sans-serif"
MONO = "ui-monospace,SFMono-Regular,Menlo,Consolas,monospace"
THEMES = {
    'light': dict(surface='#ffffff', panel='#f6f4f1', line='#ddd8d1', ink='#1d1b19', soft='#625d57',
                  warm='#d9480f', cool='#007f9e', track='#e9e4dd', tint='#fdeee6', cooltint='#e3f3f6', on='#ffffff'),
    'dark': dict(surface='#14161a', panel='#1c1f24', line='#343941', ink='#f0eeea', soft='#a5a199',
                 warm='#f0641e', cool='#22a3bb', track='#2c3138', tint='#3a2016', cooltint='#12313a', on='#14161a'),
}


class Figure:
    """A drawing that is made once for each theme."""

    def __init__(self, title, height, theme):
        self.color = THEMES[theme]
        self.parts = []
        self.title, self.height = title, height
        self.box(0.5, 0.5, WIDTH - 1, height - 1, 'surface', 12, 'line')

    def box(self, x, y, width, height, fill, radius=0, stroke=None, dashed=False):
        outline = f' stroke="{self.color[stroke]}"' if stroke else ''
        dash = ' stroke-dasharray="5 4"' if dashed else ''
        self.parts.append(f'<rect x="{x:.1f}" y="{y:.1f}" width="{width:.1f}" height="{height:.1f}" '
                          f'rx="{radius}" fill="{self.color[fill]}"{outline}{dash}/>')

    def bar(self, x, y, width, height, fill):
        """A bar from a left baseline: square there, rounded at its end."""
        r = min(4, width)
        self.parts.append(f'<path d="M{x} {y}h{width - r:.1f}a{r} {r} 0 0 1 {r} {r}v{height - 2 * r}'
                          f'a{r} {r} 0 0 1 -{r} {r}h-{width - r:.1f}z" fill="{self.color[fill]}"/>')

    def text(self, x, y, words, size=14, fill='ink', weight=400, anchor='start', mono=False):
        self.parts.append(f'<text x="{x:.1f}" y="{y:.1f}" font-size="{size}" font-weight="{weight}" '
                          f'text-anchor="{anchor}" fill="{self.color[fill]}" '
                          f'font-family="{MONO if mono else SANS}">{escape(str(words))}</text>')

    def line(self, points, stroke='line', width=1, arrow=False):
        path = 'M' + 'L'.join(f'{x:.1f} {y:.1f}' for x, y in points)
        end = f' marker-end="url(#{stroke})"' if arrow else ''
        self.parts.append(f'<path d="{path}" fill="none" stroke="{self.color[stroke]}" stroke-width="{width}"{end}/>')

    def heading(self, words, note):
        self.text(28, 42, words, 19, weight=650)
        self.text(28, 64, note, 14, 'soft')

    def svg(self):
        heads = ''.join(f'<marker id="{name}" viewBox="0 0 8 8" refX="7" refY="4" markerWidth="7" markerHeight="7" '
                        f'orient="auto"><path d="M0 0L8 4L0 8z" fill="{self.color[name]}"/></marker>'
                        for name in ('soft', 'warm', 'cool'))
        return ('<!-- SPDX-License-Identifier: GPL-2.0-or-later -->\n'
                f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {WIDTH} {self.height}" width="{WIDTH}" '
                f'height="{self.height}" role="img"><title>{escape(self.title)}</title><defs>{heads}</defs>\n'
                + '\n'.join(self.parts) + '\n</svg>\n')


def bars(f, rows, left, top, span, fill, show, step=32):
    """Draws labelled bars whose longest one takes `span`."""
    most = max(value for _, value in rows)
    for index, (label, value) in enumerate(rows):
        y = top + step * index
        f.text(left - 12, y + 14, label, 14, anchor='end')
        f.bar(left, y, max(2, value / most * span), 18, fill(label))
        f.text(left + max(2, value / most * span) + 9, y + 14, show(value), 13, 'soft')
