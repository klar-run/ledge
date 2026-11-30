#!/usr/bin/env python3
"""Writes the Ledge ring as SVG: the live-activity ring from the island, a spectrum swept round a circle.
   python3 scripts/make-mark.py   → Resources/Brand/icon.svg (macOS app icon, 1024 canvas) and Resources/Brand/mark.svg (logo)
SVG has no conic gradient, so the ring is drawn as short arcs whose colours blend round the circle."""
import math, pathlib

STOPS = [(0.00, (0xB3, 0x6B, 0xFF)), (0.25, (0xFF, 0x5F, 0xB0)), (0.50, (0xFF, 0x9A, 0x4D)),
         (0.75, (0x4D, 0xC9, 0xFF)), (1.00, (0xB3, 0x6B, 0xFF))]

def colour(t):
    for (a, ca), (b, cb) in zip(STOPS, STOPS[1:]):
        if a <= t <= b:
            k = (t - a) / (b - a)
            return '#%02X%02X%02X' % tuple(round(x + (y - x) * k) for x, y in zip(ca, cb))
    return '#B36BFF'

def ring(cx, cy, r, width, segments=180):
    out = []
    for i in range(segments):
        a0 = 2 * math.pi * i / segments - math.pi / 2           # start at 12 o'clock, clockwise like CSS conic-gradient
        a1 = 2 * math.pi * (i + 1.6) / segments - math.pi / 2    # slight overlap hides seams
        x0, y0 = cx + r * math.cos(a0), cy + r * math.sin(a0)
        x1, y1 = cx + r * math.cos(a1), cy + r * math.sin(a1)
        out.append(f'<path d="M{x0:.2f} {y0:.2f}A{r} {r} 0 0 1 {x1:.2f} {y1:.2f}" stroke="{colour((i + .5) / segments)}"/>')
    return f'<g fill="none" stroke-width="{width}">' + ''.join(out) + '</g>'

def icon(canvas, x, y, size, radius, shadow):
    cx = cy = canvas / 2
    r, w = size * 0.255, size * 0.085
    rings = ring(cx, cy, r, w)
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {canvas} {canvas}" role="img" aria-label="Ledge"><title>Ledge</title>
<defs>
<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#16171F"/><stop offset="1" stop-color="#050507"/></linearGradient>
<linearGradient id="rim" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".22"/><stop offset=".45" stop-color="#fff" stop-opacity=".04"/><stop offset="1" stop-color="#fff" stop-opacity=".1"/></linearGradient>
<filter id="glow" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="{size * 0.045:.1f}"/></filter>
{'<filter id="drop" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dx="0" dy="14" stdDeviation="16" flood-color="#000" flood-opacity=".35"/></filter>' if shadow else ''}
</defs>
<rect x="{x}" y="{y}" width="{size}" height="{size}" rx="{radius}" fill="url(#bg)"{' filter="url(#drop)"' if shadow else ''}/>
<g filter="url(#glow)" opacity=".75">{rings}</g>
{rings}
<rect x="{x + 1.5}" y="{y + 1.5}" width="{size - 3}" height="{size - 3}" rx="{radius - 1.5}" fill="none" stroke="url(#rim)" stroke-width="3"/>
</svg>
'''

brand = pathlib.Path(__file__).resolve().parent.parent / 'Resources' / 'Brand'
(brand / 'icon.svg').write_text(icon(1024, 100, 100, 824, 186, shadow=True))   # macOS icon grid: 824 body on a 1024 canvas
(brand / 'mark.svg').write_text(icon(824, 0, 0, 824, 186, shadow=False))       # full-bleed logo for web and listings
print('Wrote', brand / 'icon.svg', 'and', brand / 'mark.svg')
