#!/usr/bin/env python3
"""Writes the app icon prototypes as SVG files next to this script."""
import math, pathlib

OUT = pathlib.Path(__file__).parent
C30 = math.cos(math.radians(30))

def iso(x, y, z, s, cx=512, cy=512):
    """x runs down-right, y down-left, z up."""
    return (cx + (x - y) * C30 * s, cy + (x + y) * 0.5 * s - z * s)

def path(points, close=True):
    return "M" + " L".join(f"{x:.1f} {y:.1f}" for x, y in points) + (" Z" if close else "")

def grid(step=64, opacity=.14):
    lines = []
    for i in range(-8, 9):
        p, major = 512 + i * step, i % 4 == 0
        o, w = (opacity * 1.9, 3) if major else (opacity, 2)
        lines.append(f'<path d="M{p} 0V1024M0 {p}H1024" stroke="#fff" stroke-opacity="{o:.2f}" stroke-width="{w}"/>')
    return "".join(lines)

def icon(name, body, top="#35C2FF", bottom="#0A5BE0", with_grid=True):
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<defs>
 <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{top}"/><stop offset="1" stop-color="{bottom}"/></linearGradient>
 <linearGradient id="rim" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".65"/><stop offset=".4" stop-color="#fff" stop-opacity=".08"/><stop offset="1" stop-color="#fff" stop-opacity=".25"/></linearGradient>
 <linearGradient id="white" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff"/><stop offset="1" stop-color="#D8ECFF"/></linearGradient>
 <linearGradient id="steel" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#F4F7FA"/><stop offset="1" stop-color="#9AAABD"/></linearGradient>
 <filter id="drop" x="-30%" y="-30%" width="160%" height="160%"><feDropShadow dx="0" dy="18" stdDeviation="20" flood-color="#012A6B" flood-opacity=".45"/></filter>
 <clipPath id="tile"><rect x="100" y="100" width="824" height="824" rx="186"/></clipPath>
</defs>
<rect x="100" y="100" width="824" height="824" rx="186" fill="url(#bg)" style="filter:drop-shadow(0 12px 18px rgba(0,0,0,.28))"/>
<g clip-path="url(#tile)">{grid() if with_grid else ""}{body}</g>
<rect x="102" y="102" width="820" height="820" rx="184" fill="none" stroke="url(#rim)" stroke-width="4"/>
</svg>'''
    (OUT / f"{name}.svg").write_text(svg)

# A: drafting-line S with calipers across it, the closest relative of Xcode's icon.
def monogram():
    guides = ('<g fill="none" stroke="#fff" stroke-opacity=".38" stroke-width="3">'
              '<circle cx="512" cy="512" r="300"/><circle cx="512" cy="391" r="121"/><circle cx="512" cy="633" r="121"/>'
              '<path d="M200 270H824M200 754H824M391 180V844M633 180V844"/></g>')
    s = "M618 330 C590 290 553 270 512 270 C445 270 391 324 391 391 C391 458 445 512 512 512 C579 512 633 566 633 633 C633 700 579 754 512 754 C471 754 434 734 406 694"
    letter = (f'<g fill="none" stroke-linecap="round" filter="url(#drop)">'
              f'<path d="{s}" stroke="url(#white)" stroke-width="86"/></g>'
              f'<path d="{s}" fill="none" stroke="#1E86EE" stroke-width="5" stroke-dasharray="22 16"/>'
              + "".join(f'<circle cx="{x}" cy="{y}" r="11" fill="#0A5BE0"/>' for x, y in [(512,270),(391,391),(512,512),(633,633),(512,754)]))
    ticks = "".join(f'<path d="M{x} -34v{26 if i%5==0 else 14}" />' for i, x in enumerate(range(-250, 300, 18)))
    caliper = ('<g transform="translate(566 640) rotate(-34) scale(.86)" filter="url(#drop)">'
               '<rect x="-330" y="-34" width="660" height="68" rx="10" fill="url(#steel)"/>'
               f'<g stroke="#34465C" stroke-width="4">{ticks}</g>'
               '<path d="M-330 -34h62v200l-36 -26l-26 -58z" fill="url(#steel)"/>'
               '<path d="M-130 -48h150v96h-32l-8 24h-54v94l-34 -26l-22 -58z" fill="#2B3A4F"/>'
               '<rect x="-104" y="-26" width="98" height="46" rx="8" fill="#BFE6C8"/>'
               '<circle cx="44" cy="46" r="20" fill="url(#steel)" stroke="#34465C" stroke-width="5"/></g>')
    icon("a-monogram-calipers", guides + letter + caliper)

# B: solid cube minus a cylinder, the signature OpenSCAD difference().
def solid():
    s = 150
    P = lambda x, y, z: iso(x, y, z, s, 512, 502)
    top = [P(-1,-1,1), P(1,-1,1), P(1,1,1), P(-1,1,1)]
    left = [P(-1,1,1), P(1,1,1), P(1,1,-1), P(-1,1,-1)]
    right = [P(1,1,1), P(1,-1,1), P(1,-1,-1), P(1,1,-1)]
    cx, cy = P(0, 0, 1)
    rx, ry = .62 * s * C30 * math.sqrt(2), .62 * s * .5 * math.sqrt(2)
    hole = f'<ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="{ry}"'
    body = (f'<ellipse cx="512" cy="800" rx="270" ry="52" fill="#012A6B" opacity=".25"/>'
            f'<g stroke="#fff" stroke-width="6" stroke-linejoin="round">'
            f'<path d="{path(top)}" fill="#FFFFFF"/><path d="{path(left)}" fill="#BFE0FF" /><path d="{path(right)}" fill="#7FBBF7"/></g>'
            f'<clipPath id="hole">{hole}/></clipPath>{hole} fill="#0B55C4"/>'
            f'<g clip-path="url(#hole)"><ellipse cx="{cx}" cy="{cy+62}" rx="{rx}" ry="{ry}" fill="#063579"/></g>'
            f'{hole} fill="none" stroke="#fff" stroke-width="8"/>')
    icon("b-solid-difference", body)

# C: blueprint wireframe with hidden edges and a dimension line.
def blueprint():
    s = 148
    P = lambda x, y, z: iso(x, y, z, s, 512, 480)
    line = lambda a, b: path([P(*a), P(*b)], False)
    visible = [path([P(-1,-1,1), P(1,-1,1), P(1,1,1), P(-1,1,1)]),
               path([P(-1,1,1), P(-1,1,-1), P(1,1,-1), P(1,-1,-1), P(1,-1,1)], False), line((1,1,1), (1,1,-1))]
    hidden = [line((-1,-1,-1), p) for p in [(-1,-1,1), (1,-1,-1), (-1,1,-1)]]
    cx, cy = P(0, 0, 1)
    rx, ry = .6 * s * C30 * math.sqrt(2), .6 * s * .5 * math.sqrt(2)
    d = 2 * s
    cyl = (f'<g fill="none" stroke="#7CE7FF" stroke-width="7" stroke-dasharray="20 14">'
           f'<ellipse cx="{cx}" cy="{cy+d}" rx="{rx}" ry="{ry}"/><path d="M{cx-rx} {cy}v{d}M{cx+rx} {cy}v{d}"/></g>'
           f'<ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="{ry}" fill="#fff" fill-opacity=".16" stroke="#fff" stroke-width="14"/>')
    a, b = P(-1, 1.32, -1), P(1, 1.32, -1)
    dim = (f'<g stroke="#FFD34D" stroke-width="7" fill="#FFD34D"><path d="{path([a,b],False)}"/>'
           f'<path d="{line((-1,1.06,-1),(-1,1.42,-1))}{line((1,1.06,-1),(1,1.42,-1))}"/>'
           + "".join(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="11" stroke="none"/>' for x, y in (a, b)) + '</g>')
    body = (f'<g fill="none" stroke="#fff" stroke-width="5" stroke-opacity=".55" stroke-dasharray="16 14">{"".join(f"<path d={chr(34)}{p}{chr(34)}/>" for p in hidden)}</g>'
            + cyl
            + f'<g fill="none" stroke="#fff" stroke-width="16" stroke-linejoin="round" stroke-linecap="round" filter="url(#drop)">{"".join(f"<path d={chr(34)}{p}{chr(34)}/>" for p in visible)}</g>'
            + dim)
    icon("c-blueprint-wireframe", body, "#1C8CF0", "#06348F")

# D: code braces around a solid, for "editor".
def braces():
    s = 118
    P = lambda x, y, z: iso(x, y, z, s, 512, 512)
    faces = [([P(-1,-1,1), P(1,-1,1), P(1,1,1), P(-1,1,1)], "#FFE27A"),
             ([P(-1,1,1), P(1,1,1), P(1,1,-1), P(-1,1,-1)], "#FFC531"),
             ([P(1,1,1), P(1,-1,1), P(1,-1,-1), P(1,1,-1)], "#EE9A0F")]
    cube = "".join(f'<path d="{path(p)}" fill="{c}" stroke="{c}" stroke-width="10" stroke-linejoin="round"/>' for p, c in faces)
    brace = "M330 266 C270 266 256 296 256 350 V440 C256 482 232 512 188 512 C232 512 256 542 256 584 V674 C256 728 270 758 330 758"
    body = (f'<g filter="url(#drop)"><g fill="none" stroke="url(#white)" stroke-width="58" stroke-linecap="round" stroke-linejoin="round">'
            f'<path d="{brace}"/><path d="{brace}" transform="matrix(-1 0 0 1 1024 0)"/></g>{cube}</g>')
    icon("d-braces-solid", body)

# E: D with the OpenSCAD logo in place of the cube, in white and in yellow.
def braces_logo():
    logo = (OUT / "openscad-logo.path").read_text().strip()
    brace = "M330 266 C270 266 256 296 256 350 V440 C256 482 232 512 188 512 C232 512 256 542 256 584 V674 C256 728 270 758 330 758"
    for name, fill in (("e-braces-logo-white", "url(#white)"), ("f-braces-logo-yellow", "#FFCE2E")):
        body = (f'<g filter="url(#drop)"><g fill="none" stroke="url(#white)" stroke-width="58" stroke-linecap="round" stroke-linejoin="round">'
                f'<path d="{brace}" transform="translate(-28 0)"/><path d="{brace}" transform="matrix(-1 0 0 1 1052 0)"/></g>'
                f'<g transform="translate(512 512) scale(18.6) translate(-12.1 -12)"><path d="{logo}" fill="{"#fff" if fill.startswith("url") else fill}"/></g></g>')
        icon(name, body)

monogram(); solid(); blueprint(); braces(); braces_logo()
