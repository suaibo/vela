#!/usr/bin/env python3
"""
Vela Brand Motion System — After Effects / Bodymovin Lottie (v5.9.6, 60fps) Generator
=====================================================================================
Generates 7 museum-grade, luxury-minimalist Lottie JSON motion assets into
`assets/animations/` with strict Flutter `lottie: ^3.3.3` compatibility.

Brand Palette (Normalized RGB 0..1):
  - Klein Electric Cobalt : #2E6BFF -> [0.180, 0.420, 1.000, 1]
  - Glacial Cyan          : #5CE1E6 -> [0.361, 0.882, 0.902, 1]
  - Porcelain Ice         : #F5F6FA -> [0.961, 0.965, 0.980, 1]
  - Jade Mint             : #22C58B -> [0.133, 0.773, 0.545, 1]
  - Signal Vermilion      : #FF6B4A -> [1.000, 0.420, 0.290, 1]
  - Deep Slate Ring       : #2A3147 -> [0.165, 0.192, 0.278, 1]

Usage:
  python tool/generate_lottie_assets.py
"""

from __future__ import annotations

import json
import math
from pathlib import Path
from typing import Any, Callable, Sequence

# =============================================================================
# 1. BRAND DESIGN TOKENS & CUBIC-BEZIER MOTION CURVES
# =============================================================================

LOTTIE_VERSION = "5.9.6"
FPS = 60

# Brand Colors (RGBA normalized 0..1)
KLEIN_COBALT = [0.180, 0.420, 1.000, 1]       # #2E6BFF
GLACIAL_CYAN = [0.361, 0.882, 0.902, 1]       # #5CE1E6
PORCELAIN_ICE = [0.961, 0.965, 0.980, 1]      # #F5F6FA
JADE_MINT = [0.133, 0.773, 0.545, 1]          # #22C58B
SIGNAL_VERMILION = [1.000, 0.420, 0.290, 1]   # #FF6B4A
DEEP_SLATE = [0.165, 0.192, 0.278, 1]         # #2A3147

# Precision Cubic-Bezier Easing Handles: ((ox, oy), (ix, iy))
# Zero linear easing anywhere; every curve is intentionally sculpted.
EASE_BREATHE = ((0.42, 0.00), (0.58, 1.00))           # Silky breathing symmetry
EASE_SILK = ((0.45, 0.05), (0.55, 0.95))              # Fluid luxury glide
EASE_ORBIT_CRUISE = ((0.36, 0.26), (0.64, 0.74))      # Continuous-slope Keplerian cruise (slope 0.722 at both ends)
EASE_ORBIT_GENTLE = ((0.38, 0.30), (0.62, 0.70))      # Ultra-smooth continuous-slope rotation (slope 0.789 at both ends)
EASE_TENSION_OUT = ((0.22, 1.00), (0.36, 1.00))       # Architectural fast-in, calm deceleration
EASE_TENSION_IN = ((0.64, 0.00), (0.78, 0.00))        # Taut pull-in
EASE_EXPO_OUT = ((0.16, 1.00), (0.30, 1.00))          # Acoustic ripple expansion
EASE_EXPO_IN = ((0.70, 0.00), (0.84, 0.00))           # Swift clean retreat
EASE_SPRING = ((0.34, 1.24), (0.64, 1.00))            # Refined elastic tension overshoot
EASE_MICRO_SPRING = ((0.28, 1.12), (0.52, 1.00))      # Subtle jewel-like snap
EASE_SOFT_IN_OUT = ((0.37, 0.00), (0.63, 1.00))       # Cosine-like organic harmonic

KAPPA = 0.5522847498  # Exact cubic Bezier circle/ellipse tangent factor


def _r(val: float, ndigits: int = 4) -> float | int:
    """Round floats cleanly while keeping exact integers tidy."""
    rounded = round(float(val), ndigits)
    if rounded == 0.0:
        return 0
    if abs(rounded - round(rounded)) < 1e-9:
        return int(round(rounded))
    return rounded


def lerp_color(c1: list[float], c2: list[float], t: float) -> list[float]:
    """Interpolate two normalized RGBA colors."""
    t = max(0.0, min(1.0, t))
    return [
        round(c1[0] + (c2[0] - c1[0]) * t, 3),
        round(c1[1] + (c2[1] - c1[1]) * t, 3),
        round(c1[2] + (c2[2] - c1[2]) * t, 3),
        1,
    ]


# =============================================================================
# 2. BODYMOVIN v5.9.6 CORE PRIMITIVE BUILDERS
# =============================================================================

def static_prop(value: Any) -> dict[str, Any]:
    return {"a": 0, "k": value}


def kf_scalar(
    keyframes: Sequence[tuple[float, float, tuple[tuple[float, float], tuple[float, float]] | None]],
) -> dict[str, Any]:
    """
    Build Bodymovin 5.x animated 1D scalar property (r, o, w, tm.s, tm.e, tm.o).
    Each entry: (frame, value, ease_or_None). Last entry must have ease=None.
    """
    out: list[dict[str, Any]] = []
    n = len(keyframes)
    for idx, (t, val, ease) in enumerate(keyframes):
        if idx < n - 1:
            (ox, oy), (ix, iy) = ease or EASE_BREATHE
            out.append({
                "t": _r(t, 3),
                "s": [_r(val)],
                "o": {"x": [_r(ox)], "y": [_r(oy)]},
                "i": {"x": [_r(ix)], "y": [_r(iy)]},
            })
        else:
            out.append({
                "t": _r(t, 3),
                "s": [_r(val)],
            })
    return {"a": 1, "k": out}


def kf_point2d(
    keyframes: Sequence[tuple[float, tuple[float, float], tuple[tuple[float, float], tuple[float, float]] | None]],
) -> dict[str, Any]:
    """
    Build Bodymovin 5.x animated 2D point/size property (el.s, rc.s, gf.s, gf.e).
    Uses exact 2-element o/i arrays to satisfy Flutter lottie multiDimensional parser.
    """
    out: list[dict[str, Any]] = []
    n = len(keyframes)
    for idx, (t, (vx, vy), ease) in enumerate(keyframes):
        if idx < n - 1:
            (ox, oy), (ix, iy) = ease or EASE_BREATHE
            out.append({
                "t": _r(t, 3),
                "s": [_r(vx), _r(vy)],
                "o": {"x": [_r(ox), _r(ox)], "y": [_r(oy), _r(oy)]},
                "i": {"x": [_r(ix), _r(ix)], "y": [_r(iy), _r(iy)]},
            })
        else:
            out.append({
                "t": _r(t, 3),
                "s": [_r(vx), _r(vy)],
            })
    return {"a": 1, "k": out}


def kf_scale(
    keyframes: Sequence[tuple[float, tuple[float, float], tuple[tuple[float, float], tuple[float, float]] | None]],
) -> dict[str, Any]:
    """Build Bodymovin 5.x animated 3D layer/group scale property [sx, sy, 100]."""
    out: list[dict[str, Any]] = []
    n = len(keyframes)
    for idx, (t, (sx, sy), ease) in enumerate(keyframes):
        if idx < n - 1:
            (ox, oy), (ix, iy) = ease or EASE_BREATHE
            out.append({
                "t": _r(t, 3),
                "s": [_r(sx), _r(sy), 100],
                "o": {"x": [_r(ox), _r(ox), _r(ox)], "y": [_r(oy), _r(oy), _r(oy)]},
                "i": {"x": [_r(ix), _r(ix), _r(ix)], "y": [_r(iy), _r(iy), _r(iy)]},
            })
        else:
            out.append({
                "t": _r(t, 3),
                "s": [_r(sx), _r(sy), 100],
            })
    return {"a": 1, "k": out}


def kf_position(
    keyframes: Sequence[
        tuple[
            float,
            tuple[float, float],
            tuple[tuple[float, float], tuple[float, float]] | None,
            tuple[float, float] | None,
            tuple[float, float] | None,
        ]
    ],
) -> dict[str, Any]:
    """
    Build Bodymovin 5.x animated spatial position property [x, y, 0] with optional
    cubic Bezier spatial tangents `to` (out-tangent) and `ti` (in-tangent).
    Each entry: (frame, (x, y), ease, to_xy, ti_xy).
    """
    out: list[dict[str, Any]] = []
    n = len(keyframes)
    for idx, (t, (x, y), ease, to_xy, ti_xy) in enumerate(keyframes):
        if idx < n - 1:
            (ox, oy), (ix, iy) = ease or EASE_BREATHE
            kf: dict[str, Any] = {
                "t": _r(t, 3),
                "s": [_r(x), _r(y), 0],
                "o": {"x": [_r(ox)], "y": [_r(oy)]},
                "i": {"x": [_r(ix)], "y": [_r(iy)]},
            }
            if to_xy is not None:
                kf["to"] = [_r(to_xy[0]), _r(to_xy[1]), 0]
            if ti_xy is not None:
                kf["ti"] = [_r(ti_xy[0]), _r(ti_xy[1]), 0]
            out.append(kf)
        else:
            out.append({
                "t": _r(t, 3),
                "s": [_r(x), _r(y), 0],
            })
    return {"a": 1, "k": out}


def kf_continuous_rotation(
    op: int,
    start_deg: float,
    delta_deg: float,
    segments: int = 2,
    ease: tuple[tuple[float, float], tuple[float, float]] = EASE_ORBIT_CRUISE,
) -> dict[str, Any]:
    """
    Continuous seamless rotation/offset sweep with matched C1 boundary tangent slopes.
    Never linear; glides organically across the loop seam.
    """
    kfs: list[tuple[float, float, tuple[tuple[float, float], tuple[float, float]] | None]] = []
    for k in range(segments + 1):
        frac = k / segments
        t = frac * op
        val = start_deg + delta_deg * frac
        kfs.append((t, val, ease if k < segments else None))
    return kf_scalar(kfs)


def kf_elliptical_orbit(
    cx: float,
    cy: float,
    rx: float,
    ry: float,
    tilt_deg: float,
    op: int,
    clockwise: bool = True,
    start_quadrant: int = 0,
    ease: tuple[tuple[float, float], tuple[float, float]] = EASE_ORBIT_GENTLE,
) -> dict[str, Any]:
    """
    Generate an exact 4-segment cubic Bezier spatial elliptical orbit using `to`/`ti`
    spatial tangents with KAPPA = 0.55228475. Loops seamlessly over [0, op].
    """
    rad = math.radians(tilt_deg)
    cos_a = math.cos(rad)
    sin_a = math.sin(rad)

    def rot(px: float, py: float) -> tuple[float, float]:
        return (px * cos_a - py * sin_a, px * sin_a + py * cos_a)

    # Local 4 cardinal points on unrotated ellipse and unit tangent directions (CW in screen coords)
    # Screen coordinates: +x right, +y down. Clockwise angles: 0, +pi/2, +pi, +3pi/2.
    sign = 1.0 if clockwise else -1.0
    pts_local = []
    tans_out_local = []
    tans_in_local = []
    for q in range(4):
        idx = (start_quadrant + q) % 4
        theta = sign * idx * (math.pi / 2.0)
        x = rx * math.cos(theta)
        y = ry * math.sin(theta)
        # Derivative d/dtheta = (-rx*sin, ry*cos), multiplied by sign for direction of travel
        tx = -rx * math.sin(theta) * sign * KAPPA
        ty = ry * math.cos(theta) * sign * KAPPA
        pts_local.append((x, y))
        tans_out_local.append((tx, ty))
        tans_in_local.append((-tx, -ty))

    kfs = []
    for step in range(5):
        q = step % 4
        next_q = (step + 1) % 4
        t = (step / 4.0) * op
        px, py = rot(*pts_local[q])
        if step < 4:
            to_xy = rot(*tans_out_local[q])
            ti_xy = rot(*tans_in_local[next_q])
            kfs.append((t, (cx + px, cy + py), ease, to_xy, ti_xy))
        else:
            kfs.append((t, (cx + px, cy + py), None, None, None))
    return kf_position(kfs)


def build_harmonic_wave_keyframes(
    op: int,
    fn: Callable[[float], float],
    dfn: Callable[[float], float],
    knots: Sequence[float],
    as_2d_with_fixed_x: float | None = None,
) -> dict[str, Any]:
    """
    Convert any smooth periodic 1D curve f(u), df/du (for u in [0, 1]) into exact
    cubic-Hermite Bezier keyframes over [0, op]. Guarantees:
      - Zero linear easing (all handles mathematically derived from f'(u))
      - C1 velocity continuity across the t=0 / t=op loop boundary
      - Exact value match at t=0 and t=op
    """
    sorted_knots = sorted(set([0.0, 1.0, *[float(u) for u in knots if 0.0 < u < 1.0]]))
    scalar_kfs = []
    point_kfs = []

    for idx in range(len(sorted_knots)):
        u0 = sorted_knots[idx]
        v0 = fn(u0)
        t0 = u0 * op
        if idx < len(sorted_knots) - 1:
            u1 = sorted_knots[idx + 1]
            v1 = fn(u1)
            du = u1 - u0
            dv = v1 - v0
            if abs(dv) < 1e-4:
                # Flat segment fallback: gentle S-curve ease
                ease = EASE_BREATHE
            else:
                # Exact Hermite tangent slopes in normalized segment coordinates
                s0 = dfn(u0) * du / dv
                s1 = dfn(u1) * du / dv
                # Place x-handles at 1/3 and 2/3, clamping y-handles cleanly to avoid extreme overshoot
                ox = 0.3333
                ix = 0.6667
                oy = max(-0.35, min(1.35, s0 / 3.0))
                iy = max(-0.35, min(1.35, 1.0 - s1 / 3.0))
                # Ensure handle is never accidentally collinear linear (ox==oy and ix==iy)
                if abs(ox - oy) < 0.02 and abs(ix - iy) < 0.02:
                    ease = EASE_ORBIT_GENTLE
                else:
                    ease = ((ox, oy), (ix, iy))
            if as_2d_with_fixed_x is not None:
                point_kfs.append((t0, (as_2d_with_fixed_x, v0), ease))
            else:
                scalar_kfs.append((t0, v0, ease))
        else:
            # Force exact closure at u=1.0 == u=0.0
            v_end = fn(0.0)
            if as_2d_with_fixed_x is not None:
                point_kfs.append((op, (as_2d_with_fixed_x, v_end), None))
            else:
                scalar_kfs.append((op, v_end, None))

    if as_2d_with_fixed_x is not None:
        return kf_point2d(point_kfs)
    return kf_scalar(scalar_kfs)


def sample_cosine_wave_prop(
    op: int,
    min_val: float,
    max_val: float,
    cycles: int,
    phase: float,
    as_2d_with_fixed_x: float | None = None,
) -> dict[str, Any]:
    """
    Build a silky, exact-looping cosine oscillation with arbitrary phase offset in [0, 1).
    Places knots at every natural trough & crest plus u=0 and u=1, producing authentic
    cubic-bezier easing with C1 seamlessness across the loop boundary.
    """
    mid = 0.5 * (min_val + max_val)
    amp = 0.5 * (max_val - min_val)
    omega = 2.0 * math.pi * cycles

    def fn(u: float) -> float:
        return mid - amp * math.cos(omega * u + 2.0 * math.pi * phase)

    def dfn(u: float) -> float:
        return amp * omega * math.sin(omega * u + 2.0 * math.pi * phase)

    # Find all natural extrema (sin = 0 -> omega*u + 2*pi*phase = k*pi)
    raw_knots = []
    for k in range(-4, cycles * 2 + 5):
        u = (k * 0.5 - phase) / cycles
        if 0.025 < u < 0.975:
            raw_knots.append(u)

    # Also add midpoint knots if gap from 0 or 1 is larger than half-period
    return build_harmonic_wave_keyframes(op, fn, dfn, raw_knots, as_2d_with_fixed_x=as_2d_with_fixed_x)


# =============================================================================
# 3. SHAPE & LAYER CONSTRUCTORS
# =============================================================================

def transform_block(
    p: dict[str, Any] | None = None,
    a: dict[str, Any] | None = None,
    s: dict[str, Any] | None = None,
    r: dict[str, Any] | None = None,
    o: dict[str, Any] | None = None,
    for_group: bool = False,
) -> dict[str, Any]:
    if for_group:
        return {
            "ty": "tr",
            "p": p or static_prop([0, 0]),
            "a": a or static_prop([0, 0]),
            "s": s or static_prop([100, 100]),
            "r": r or static_prop(0),
            "o": o or static_prop(100),
            "sk": static_prop(0),
            "sa": static_prop(0),
            "nm": "Transform",
        }
    return {
        "o": o or static_prop(100),
        "r": r or static_prop(0),
        "p": p or static_prop([0, 0, 0]),
        "a": a or static_prop([0, 0, 0]),
        "s": s or static_prop([100, 100, 100]),
    }


def shape_ellipse(
    size: dict[str, Any] | tuple[float, float],
    pos: tuple[float, float] = (0, 0),
    name: str = "Ellipse",
    direction: int = 1,
) -> dict[str, Any]:
    s_prop = size if isinstance(size, dict) else static_prop([_r(size[0]), _r(size[1])])
    return {
        "ty": "el",
        "d": direction,
        "p": static_prop([_r(pos[0]), _r(pos[1])]),
        "s": s_prop,
        "nm": name,
        "hd": False,
    }


def shape_rect(
    size: dict[str, Any] | tuple[float, float],
    radius: float | dict[str, Any] = 0,
    pos: tuple[float, float] = (0, 0),
    name: str = "Rectangle",
    direction: int = 1,
) -> dict[str, Any]:
    s_prop = size if isinstance(size, dict) else static_prop([_r(size[0]), _r(size[1])])
    r_prop = radius if isinstance(radius, dict) else static_prop(_r(radius))
    return {
        "ty": "rc",
        "d": direction,
        "p": static_prop([_r(pos[0]), _r(pos[1])]),
        "s": s_prop,
        "r": r_prop,
        "nm": name,
        "hd": False,
    }


def shape_polystar(
    points: int,
    outer_r: float | dict[str, Any],
    inner_r: float | dict[str, Any],
    pos: tuple[float, float] = (0, 0),
    rotation: float | dict[str, Any] = 0,
    outer_round: float = 0,
    inner_round: float = 0,
    star_type: int = 1,
    name: str = "Star",
) -> dict[str, Any]:
    item: dict[str, Any] = {
        "ty": "sr",
        "sy": star_type,
        "d": 1,
        "pt": static_prop(points),
        "p": static_prop([_r(pos[0]), _r(pos[1])]),
        "r": rotation if isinstance(rotation, dict) else static_prop(_r(rotation)),
        "or": outer_r if isinstance(outer_r, dict) else static_prop(_r(outer_r)),
        "os": static_prop(_r(outer_round)),
        "nm": name,
        "hd": False,
    }
    if star_type == 1:
        item["ir"] = inner_r if isinstance(inner_r, dict) else static_prop(_r(inner_r))
        item["is"] = static_prop(_r(inner_round))
    return item


def shape_path_line(
    p0: tuple[float, float],
    p1: tuple[float, float],
    name: str = "Line Path",
) -> dict[str, Any]:
    return {
        "ty": "sh",
        "d": 1,
        "ks": {
            "a": 0,
            "k": {
                "i": [[0, 0], [0, 0]],
                "o": [[0, 0], [0, 0]],
                "v": [[_r(p0[0]), _r(p0[1])], [_r(p1[0]), _r(p1[1])]],
                "c": False,
            },
        },
        "nm": name,
        "hd": False,
    }


def shape_fill(
    color: list[float],
    opacity: int | float | dict[str, Any] = 100,
    name: str = "Fill",
) -> dict[str, Any]:
    o_prop = opacity if isinstance(opacity, dict) else static_prop(_r(opacity))
    return {
        "ty": "fl",
        "c": static_prop(color),
        "o": o_prop,
        "r": 1,
        "fillEnabled": True,
        "nm": name,
        "hd": False,
    }


def shape_stroke(
    color: list[float],
    width: float | dict[str, Any],
    opacity: int | float | dict[str, Any] = 100,
    dashes: tuple[float, float, float] | None = None,
    name: str = "Stroke",
) -> dict[str, Any]:
    w_prop = width if isinstance(width, dict) else static_prop(_r(width))
    o_prop = opacity if isinstance(opacity, dict) else static_prop(_r(opacity))
    st: dict[str, Any] = {
        "ty": "st",
        "c": static_prop(color),
        "o": o_prop,
        "w": w_prop,
        "lc": 2,  # Round cap
        "lj": 2,  # Round join
        "ml": 4,
        "nm": name,
        "hd": False,
    }
    if dashes is not None:
        dash_len, gap_len, offset_val = dashes
        st["d"] = [
            {"n": "d", "nm": "dash", "v": static_prop(_r(dash_len))},
            {"n": "g", "nm": "gap", "v": static_prop(_r(gap_len))},
            {"n": "o", "nm": "offset", "v": static_prop(_r(offset_val))},
        ]
    return st


def _pack_gradient_stops(
    color_stops: Sequence[tuple[float, list[float]]],
    opacity_stops: Sequence[tuple[float, float]] | None = None,
) -> dict[str, Any]:
    """
    Pack Bodymovin gradient color + optional opacity stops with exact `p` before `k`.
    Note: Whenever opacity_stops are provided, positions align strictly with color_stops
    and span [0.0, ..., 1.0] for 100% Flutter lottie GradientColorParser stability.
    """
    flat: list[float | int] = []
    for pos, col in color_stops:
        flat.extend([_r(pos, 3), _r(col[0], 3), _r(col[1], 3), _r(col[2], 3)])
    if opacity_stops is not None:
        for pos, alpha in opacity_stops:
            flat.extend([_r(pos, 3), _r(alpha, 3)])
    # Key order matters: "p" MUST precede "k" for Flutter GradientFillParser/GradientStrokeParser
    return {
        "p": len(color_stops),
        "k": static_prop(flat),
    }


def shape_gradient_fill(
    color_stops: Sequence[tuple[float, list[float]]],
    start_pt: tuple[float, float],
    end_pt: tuple[float, float],
    grad_type: int = 1,  # 1 = linear, 2 = radial
    opacity_stops: Sequence[tuple[float, float]] | None = None,
    opacity: int | float | dict[str, Any] = 100,
    name: str = "Gradient Fill",
) -> dict[str, Any]:
    o_prop = opacity if isinstance(opacity, dict) else static_prop(_r(opacity))
    return {
        "ty": "gf",
        "o": o_prop,
        "r": 1,
        "t": grad_type,
        "s": static_prop([_r(start_pt[0]), _r(start_pt[1])]),
        "e": static_prop([_r(end_pt[0]), _r(end_pt[1])]),
        "g": _pack_gradient_stops(color_stops, opacity_stops),
        "nm": name,
        "hd": False,
    }


def shape_gradient_stroke(
    color_stops: Sequence[tuple[float, list[float]]],
    start_pt: tuple[float, float],
    end_pt: tuple[float, float],
    width: float | dict[str, Any],
    grad_type: int = 1,
    opacity_stops: Sequence[tuple[float, float]] | None = None,
    opacity: int | float | dict[str, Any] = 100,
    dashes: tuple[float, float, float] | None = None,
    name: str = "Gradient Stroke",
) -> dict[str, Any]:
    w_prop = width if isinstance(width, dict) else static_prop(_r(width))
    o_prop = opacity if isinstance(opacity, dict) else static_prop(_r(opacity))
    gs: dict[str, Any] = {
        "ty": "gs",
        "o": o_prop,
        "w": w_prop,
        "t": grad_type,
        "s": static_prop([_r(start_pt[0]), _r(start_pt[1])]),
        "e": static_prop([_r(end_pt[0]), _r(end_pt[1])]),
        "g": _pack_gradient_stops(color_stops, opacity_stops),
        "lc": 2,
        "lj": 2,
        "ml": 4,
        "nm": name,
        "hd": False,
    }
    if dashes is not None:
        dash_len, gap_len, offset_val = dashes
        gs["d"] = [
            {"n": "d", "nm": "dash", "v": static_prop(_r(dash_len))},
            {"n": "g", "nm": "gap", "v": static_prop(_r(gap_len))},
            {"n": "o", "nm": "offset", "v": static_prop(_r(offset_val))},
        ]
    return gs


def shape_trim_path(
    start: float | dict[str, Any],
    end: float | dict[str, Any],
    offset: float | dict[str, Any] = 0,
    mode: int = 1,  # 1 = simultaneously, 2 = individually
    name: str = "Trim Paths",
) -> dict[str, Any]:
    return {
        "ty": "tm",
        "s": start if isinstance(start, dict) else static_prop(_r(start)),
        "e": end if isinstance(end, dict) else static_prop(_r(end)),
        "o": offset if isinstance(offset, dict) else static_prop(_r(offset)),
        "m": mode,
        "nm": name,
        "hd": False,
    }


def shape_group(
    name: str,
    items: list[dict[str, Any]],
    tr: dict[str, Any] | None = None,
) -> dict[str, Any]:
    return {
        "ty": "gr",
        "nm": name,
        "it": [*items, tr or transform_block(for_group=True)],
        "hd": False,
    }


def shape_layer(
    ind: int,
    name: str,
    op: int,
    shapes: list[dict[str, Any]],
    pos: tuple[float, float] | dict[str, Any] = (0, 0),
    scale: tuple[float, float] | dict[str, Any] = (100, 100),
    rot: float | dict[str, Any] = 0,
    opacity: float | dict[str, Any] = 100,
    anchor: tuple[float, float] = (0, 0),
    parent: int | None = None,
) -> dict[str, Any]:
    p_prop = pos if isinstance(pos, dict) else static_prop([_r(pos[0]), _r(pos[1]), 0])
    s_prop = scale if isinstance(scale, dict) else static_prop([_r(scale[0]), _r(scale[1]), 100])
    r_prop = rot if isinstance(rot, dict) else static_prop(_r(rot))
    o_prop = opacity if isinstance(opacity, dict) else static_prop(_r(opacity))
    a_prop = static_prop([_r(anchor[0]), _r(anchor[1]), 0])

    layer: dict[str, Any] = {
        "ddd": 0,
        "ind": ind,
        "ty": 4,
        "nm": name,
        "sr": 1,
        "ks": transform_block(p=p_prop, a=a_prop, s=s_prop, r=r_prop, o=o_prop),
        "ao": 0,
        "shapes": shapes,
        "ip": 0,
        "op": op,
        "st": 0,
        "bm": 0,
    }
    if parent is not None:
        layer["parent"] = parent
    return layer


def make_composition(name: str, w: int, h: int, op: int, layers: list[dict[str, Any]]) -> dict[str, Any]:
    return {
        "v": LOTTIE_VERSION,
        "fr": FPS,
        "ip": 0,
        "op": op,
        "w": w,
        "h": h,
        "nm": name,
        "ddd": 0,
        "assets": [],
        "layers": layers,
    }


# =============================================================================
# 4. PHASED RIPPLE HELPER (FOR SEAMLESS STAGGERED EXPANDING RINGS)
# =============================================================================

def _build_staggered_ripple_layer(
    ind: int,
    name: str,
    op: int,
    cx: float,
    cy: float,
    color: list[float],
    phase_shift: int,
    d_min: float,
    d_max: float,
    w_start: float,
    w_end: float,
    peak_opacity: float,
) -> dict[str, Any]:
    """
    Create a single expanding acoustic ripple ring whose lifecycle is phase-shifted
    modulo `op` frames with 100% seamless loop closure at frame 0 and frame `op`.
    """
    # Canonical lifecycle over u in [0, 1]:
    #   u = 0.00 : spawn (d_min, w_start, opacity=0)
    #   u = 0.14 : bloom peak (opacity=peak_opacity)
    #   u = 0.90 : fully expanded & vanished (d_max, w_end, opacity=0)
    #   u = 0.95 : invisible reset back to d_min while opacity stays 0
    #   u = 1.00 : identical to u = 0.00
    u_bloom = 0.14
    u_end = 0.90
    u_reset = 0.95

    def eval_size(u: float) -> float:
        u = u % 1.0
        if u <= u_end:
            p = u / u_end
            # Smooth exponential-out easing curve approximation for boundary evaluation
            eased = 1.0 - math.pow(1.0 - p, 2.4)
            return d_min + (d_max - d_min) * eased
        if u <= u_reset:
            return d_max
        p = (u - u_reset) / (1.0 - u_reset)
        return d_max + (d_min - d_max) * p

    def eval_width(u: float) -> float:
        u = u % 1.0
        if u <= u_end:
            p = u / u_end
            eased = 1.0 - math.pow(1.0 - p, 1.8)
            return w_start + (w_end - w_start) * eased
        if u <= u_reset:
            return w_end
        p = (u - u_reset) / (1.0 - u_reset)
        return w_end + (w_start - w_end) * p

    def eval_opacity(u: float) -> float:
        u = u % 1.0
        if u <= u_bloom:
            p = u / u_bloom
            eased = 1.0 - math.pow(1.0 - p, 2.0)
            return peak_opacity * eased
        if u <= u_end:
            p = (u - u_bloom) / (u_end - u_bloom)
            eased = 0.5 - 0.5 * math.cos(math.pi * p)
            return peak_opacity * (1.0 - eased)
        return 0.0

    shift_u = (phase_shift % op) / float(op)

    def shifted_times(canon_events: list[tuple[float, Any]]) -> list[tuple[float, Any]]:
        """Map canonical u-events into t in [0, op] with exact boundary values."""
        events_at_t: dict[float, Any] = {}
        for u_c, meta in canon_events:
            u_t = (u_c + shift_u) % 1.0
            t = round(u_t * op, 2)
            if 0.5 < t < op - 0.5:
                events_at_t[t] = meta
        return sorted(events_at_t.items(), key=lambda x: x[0])

    # Build size keyframes (2D point)
    u0 = (-shift_u) % 1.0
    size_events = shifted_times([
        (0.0, (d_min, EASE_EXPO_OUT)),
        (u_end, (d_max, EASE_BREATHE)),
        (u_reset, (d_max, EASE_BREATHE)),
        (0.985, (d_min, EASE_BREATHE)),
    ])
    v0_size = eval_size(u0)
    size_kfs = [(0.0, (v0_size, v0_size), EASE_EXPO_OUT if u0 < u_end else EASE_BREATHE)]
    for t, (val, ease) in size_events:
        size_kfs.append((t, (val, val), ease))
    size_kfs.append((float(op), (v0_size, v0_size), None))

    # Build stroke width keyframes (1D scalar)
    w_events = shifted_times([
        (0.0, (w_start, EASE_EXPO_OUT)),
        (u_end, (w_end, EASE_BREATHE)),
        (u_reset, (w_end, EASE_BREATHE)),
        (0.985, (w_start, EASE_BREATHE)),
    ])
    v0_w = eval_width(u0)
    w_kfs = [(0.0, v0_w, EASE_EXPO_OUT if u0 < u_end else EASE_BREATHE)]
    for t, (val, ease) in w_events:
        w_kfs.append((t, val, ease))
    w_kfs.append((float(op), v0_w, None))

    # Build opacity keyframes (1D scalar)
    o_events = shifted_times([
        (0.0, (0.0, EASE_TENSION_OUT)),
        (u_bloom, (peak_opacity, EASE_BREATHE)),
        (u_end, (0.0, EASE_BREATHE)),
        (u_reset, (0.0, EASE_BREATHE)),
    ])
    v0_o = eval_opacity(u0)
    first_o_ease = EASE_TENSION_OUT if u0 < u_bloom else EASE_BREATHE
    o_kfs = [(0.0, v0_o, first_o_ease)]
    for t, (val, ease) in o_events:
        o_kfs.append((t, val, ease))
    o_kfs.append((float(op), v0_o, None))

    return shape_layer(
        ind=ind,
        name=name,
        op=op,
        pos=(cx, cy),
        opacity=kf_scalar(o_kfs),
        shapes=[
            shape_group(
                "Ripple Ring",
                [
                    shape_ellipse(kf_point2d(size_kfs), name="Ripple Circle"),
                    shape_stroke(color, kf_scalar(w_kfs), opacity=100, name="Ripple Stroke"),
                ],
            )
        ],
    )


# =============================================================================
# 5. THE 7 VELA MUSEUM-GRADE ANIMATION BUILDERS
# =============================================================================

def build_vela_orb_idle() -> dict[str, Any]:
    """
    1. vela_orb_idle.json (400x400, 240f / 4.0s seamless loop)
    Celestial Orbit Acoustic Orb:
      - 3 eccentric tilted hairline orbital rings (Klein Cobalt, Glacial Cyan, Porcelain Ice)
        with flowing Trim Paths & delicate ghost base rings
      - Breathing translucent acoustic core (94% <-> 104%) with frosted glass specular depth
      - 2 minimalist luminous satellites following exact cubic-Bezier elliptical orbits
        with subtle 2.5D depth scale modulation
    """
    w, h, op = 400, 400, 240
    cx, cy = 200.0, 200.0
    layers: list[dict[str, Any]] = []

    # Layer 1 (Top): Satellite 1 — Primary Porcelain-Cyan Micro-Orb on Orbit 1 (-28 deg, rx=148, ry=68)
    layers.append(
        shape_layer(
            ind=1,
            name="Satellite Primary (Orbit 1)",
            op=op,
            pos=kf_elliptical_orbit(cx, cy, 148, 68, -28.0, op, clockwise=True, start_quadrant=0),
            scale=kf_scale([
                (0, (100, 100), EASE_BREATHE),
                (60, (115, 115), EASE_BREATHE),
                (120, (100, 100), EASE_BREATHE),
                (180, (84, 84), EASE_BREATHE),
                (op, (100, 100), None),
            ]),
            shapes=[
                shape_group(
                    "Satellite Pearl",
                    [
                        shape_ellipse((7.5, 7.5), name="Pearl Core"),
                        shape_fill(PORCELAIN_ICE, opacity=100, name="Pearl Fill"),
                    ],
                ),
                shape_group(
                    "Satellite Halo",
                    [
                        shape_ellipse((22, 22), name="Halo Disc"),
                        shape_gradient_fill(
                            color_stops=[(0.0, GLACIAL_CYAN), (0.55, KLEIN_COBALT), (1.0, KLEIN_COBALT)],
                            opacity_stops=[(0.0, 0.55), (0.55, 0.18), (1.0, 0.0)],
                            start_pt=(0, 0),
                            end_pt=(11, 0),
                            grad_type=2,
                            name="Halo Glow",
                        ),
                    ],
                ),
            ],
        )
    )

    # Layer 2: Satellite 2 — Secondary Cyan-Cobalt Micro-Orb on Orbit 2 (+36 deg, rx=136, ry=77)
    layers.append(
        shape_layer(
            ind=2,
            name="Satellite Secondary (Orbit 2)",
            op=op,
            pos=kf_elliptical_orbit(cx, cy, 136, 77, 36.0, op, clockwise=False, start_quadrant=2),
            scale=kf_scale([
                (0, (98, 98), EASE_BREATHE),
                (60, (84, 84), EASE_BREATHE),
                (120, (100, 100), EASE_BREATHE),
                (180, (114, 114), EASE_BREATHE),
                (op, (98, 98), None),
            ]),
            shapes=[
                shape_group(
                    "Satellite 2 Core",
                    [
                        shape_ellipse((6.0, 6.0), name="Core Dot"),
                        shape_fill(GLACIAL_CYAN, opacity=100, name="Core Fill"),
                    ],
                ),
                shape_group(
                    "Satellite 2 Halo",
                    [
                        shape_ellipse((18, 18), name="Halo 2"),
                        shape_gradient_fill(
                            color_stops=[(0.0, KLEIN_COBALT), (0.6, KLEIN_COBALT), (1.0, KLEIN_COBALT)],
                            opacity_stops=[(0.0, 0.52), (0.6, 0.15), (1.0, 0.0)],
                            start_pt=(0, 0),
                            end_pt=(9, 0),
                            grad_type=2,
                            name="Halo 2 Glow",
                        ),
                    ],
                ),
            ],
        )
    )

    # Layer 3: Orbit 3 — Porcelain Ice Silk Equatorial Ring (-8 deg, 242x198)
    layers.append(
        shape_layer(
            ind=3,
            name="Orbit 3 — Porcelain Ice Silk",
            op=op,
            pos=(cx, cy),
            rot=-8.0,
            scale=kf_scale([
                (0, (98.5, 98.5), EASE_BREATHE),
                (120, (101.5, 101.5), EASE_BREATHE),
                (op, (98.5, 98.5), None),
            ]),
            shapes=[
                shape_group(
                    "Active Silk Arc",
                    [
                        shape_ellipse((242, 198), name="Silk Orbit"),
                        shape_stroke(PORCELAIN_ICE, width=1.5, opacity=74, name="Silk Stroke"),
                        shape_trim_path(
                            start=static_prop(0),
                            end=kf_scalar([
                                (0, 22, EASE_BREATHE),
                                (120, 42, EASE_BREATHE),
                                (op, 22, None),
                            ]),
                            offset=kf_continuous_rotation(op, 40, 360, segments=2, ease=EASE_ORBIT_GENTLE),
                        ),
                    ],
                ),
                shape_group(
                    "Silk Ghost Rail",
                    [
                        shape_ellipse((242, 198), name="Silk Ghost"),
                        shape_stroke(PORCELAIN_ICE, width=0.9, opacity=20, name="Ghost Stroke"),
                    ],
                ),
            ],
        )
    )

    # Layer 4: Orbit 2 — Glacial Cyan Tilted Ellipse (+36 deg, 272x154)
    layers.append(
        shape_layer(
            ind=4,
            name="Orbit 2 — Glacial Cyan",
            op=op,
            pos=(cx, cy),
            rot=36.0,
            shapes=[
                shape_group(
                    "Cyan Trim Arc",
                    [
                        shape_ellipse((272, 154), name="Cyan Orbit"),
                        shape_gradient_stroke(
                            color_stops=[(0.0, GLACIAL_CYAN), (0.55, PORCELAIN_ICE), (1.0, KLEIN_COBALT)],
                            start_pt=(-136, 0),
                            end_pt=(136, 0),
                            width=2.1,
                            opacity=88,
                            name="Cyan Grad Stroke",
                        ),
                        shape_trim_path(
                            start=static_prop(0),
                            end=kf_scalar([
                                (0, 28, EASE_BREATHE),
                                (120, 50, EASE_BREATHE),
                                (op, 28, None),
                            ]),
                            offset=kf_continuous_rotation(op, 180, -360, segments=2, ease=EASE_ORBIT_CRUISE),
                        ),
                    ],
                ),
                shape_group(
                    "Cyan Ghost Track",
                    [
                        shape_ellipse((272, 154), name="Cyan Ghost"),
                        shape_stroke(GLACIAL_CYAN, width=1.0, opacity=16, name="Cyan Ghost Stroke"),
                    ],
                ),
            ],
        )
    )

    # Layer 5: Orbit 1 — Klein Electric Cobalt Primary Ellipse (-28 deg, 296x136)
    layers.append(
        shape_layer(
            ind=5,
            name="Orbit 1 — Klein Cobalt",
            op=op,
            pos=(cx, cy),
            rot=-28.0,
            shapes=[
                shape_group(
                    "Cobalt Trim Arc",
                    [
                        shape_ellipse((296, 136), name="Cobalt Orbit"),
                        shape_gradient_stroke(
                            color_stops=[(0.0, KLEIN_COBALT), (0.65, GLACIAL_CYAN), (1.0, KLEIN_COBALT)],
                            start_pt=(-148, 0),
                            end_pt=(148, 0),
                            width=2.7,
                            opacity=94,
                            name="Cobalt Grad Stroke",
                        ),
                        shape_trim_path(
                            start=static_prop(0),
                            end=kf_scalar([
                                (0, 34, EASE_BREATHE),
                                (120, 60, EASE_BREATHE),
                                (op, 34, None),
                            ]),
                            offset=kf_continuous_rotation(op, -20, 360, segments=2, ease=EASE_ORBIT_CRUISE),
                        ),
                    ],
                ),
                shape_group(
                    "Cobalt Ghost Track",
                    [
                        shape_ellipse((296, 136), name="Cobalt Ghost"),
                        shape_stroke(KLEIN_COBALT, width=1.0, opacity=18, name="Cobalt Ghost Stroke"),
                    ],
                ),
            ],
        )
    )

    # Layer 6: Central Luminous Breathing Core (94% <-> 104%, 3-layer optical translucency)
    layers.append(
        shape_layer(
            ind=6,
            name="Core Breathing Nucleus",
            op=op,
            pos=(cx, cy),
            scale=kf_scale([
                (0, (94, 94), EASE_BREATHE),
                (120, (104, 104), EASE_BREATHE),
                (op, (94, 94), None),
            ]),
            shapes=[
                shape_group(
                    "Specular Porcelain Highlight",
                    [
                        shape_ellipse((34, 34), pos=(-10, -10), name="Specular Dot"),
                        shape_gradient_fill(
                            color_stops=[(0.0, PORCELAIN_ICE), (0.6, PORCELAIN_ICE), (1.0, GLACIAL_CYAN)],
                            opacity_stops=[(0.0, 0.85), (0.6, 0.30), (1.0, 0.0)],
                            start_pt=(-10, -10),
                            end_pt=(7, -10),
                            grad_type=2,
                            name="Specular Grad",
                        ),
                    ],
                ),
                shape_group(
                    "Inner Translucent Pearl",
                    [
                        shape_ellipse((76, 76), name="Inner Core"),
                        shape_gradient_fill(
                            color_stops=[(0.0, PORCELAIN_ICE), (0.45, GLACIAL_CYAN), (1.0, KLEIN_COBALT)],
                            opacity_stops=[(0.0, 0.94), (0.45, 0.86), (1.0, 0.72)],
                            start_pt=(-8, -8),
                            end_pt=(38, 0),
                            grad_type=2,
                            name="Inner Pearl Grad",
                        ),
                    ],
                ),
                shape_group(
                    "Core Rim Hairline",
                    [
                        shape_ellipse((82, 82), name="Core Rim"),
                        shape_stroke(PORCELAIN_ICE, width=1.2, opacity=42, name="Core Rim Stroke"),
                    ],
                ),
                shape_group(
                    "Soft Acoustic Corona",
                    [
                        shape_ellipse((136, 136), name="Corona"),
                        shape_gradient_fill(
                            color_stops=[(0.0, GLACIAL_CYAN), (0.45, KLEIN_COBALT), (1.0, KLEIN_COBALT)],
                            opacity_stops=[(0.0, 0.56), (0.45, 0.24), (1.0, 0.0)],
                            start_pt=(0, 0),
                            end_pt=(68, 0),
                            grad_type=2,
                            name="Corona Grad",
                        ),
                    ],
                ),
            ],
        )
    )

    # Layer 7: Deep Slate Architectural Calibration Ring
    layers.append(
        shape_layer(
            ind=7,
            name="Deep Slate Reference Ring",
            op=op,
            pos=(cx, cy),
            scale=kf_scale([
                (0, (100.8, 100.8), EASE_BREATHE),
                (120, (99.2, 99.2), EASE_BREATHE),
                (op, (100.8, 100.8), None),
            ]),
            shapes=[
                shape_group(
                    "Slate Ring",
                    [
                        shape_ellipse((264, 264), name="Reference Circle"),
                        shape_stroke(DEEP_SLATE, width=1.2, opacity=52, name="Slate Stroke"),
                    ],
                )
            ],
        )
    )

    # Layer 8 (Bottom): Ambient Aura Mist
    layers.append(
        shape_layer(
            ind=8,
            name="Ambient Cobalt Aura",
            op=op,
            pos=(cx, cy),
            scale=kf_scale([
                (0, (95, 95), EASE_BREATHE),
                (120, (106, 106), EASE_BREATHE),
                (op, (95, 95), None),
            ]),
            opacity=kf_scalar([
                (0, 74, EASE_BREATHE),
                (120, 100, EASE_BREATHE),
                (op, 74, None),
            ]),
            shapes=[
                shape_group(
                    "Ambient Radial Glow",
                    [
                        shape_ellipse((326, 326), name="Aura Circle"),
                        shape_gradient_fill(
                            color_stops=[(0.0, KLEIN_COBALT), (0.50, KLEIN_COBALT), (1.0, GLACIAL_CYAN)],
                            opacity_stops=[(0.0, 0.24), (0.50, 0.08), (1.0, 0.0)],
                            start_pt=(0, 0),
                            end_pt=(163, 0),
                            grad_type=2,
                            name="Aura Grad",
                        ),
                    ],
                )
            ],
        )
    )

    return make_composition("vela_orb_idle", w, h, op, layers)


def build_vela_orb_listening() -> dict[str, Any]:
    """
    2. vela_orb_listening.json (400x400, 120f / 2.0s seamless loop)
    Attentive Listening Acoustic Ripples:
      - Responsive central luminous pulse (2 focused heartbeats per loop)
      - 3 phase-staggered concentric acoustic rings expanding & dissolving smoothly
      - Outer high-responsiveness dual-arc scanner (Glacial Cyan + Klein Cobalt)
      - Restrained Signal Vermilion (#FF6B4A) live-capture micro-beacon riding the outer ring
    """
    w, h, op = 400, 400, 120
    cx, cy = 200.0, 200.0
    layers: list[dict[str, Any]] = []

    # Layer 1 (Top): Signal Vermilion Restrained Live-Capture Micro-Dot (orbiting r=158 in lockstep)
    layers.append(
        shape_layer(
            ind=1,
            name="Live Capture Vermilion Beacon",
            op=op,
            pos=kf_elliptical_orbit(cx, cy, 158, 158, 0.0, op, clockwise=True, start_quadrant=3, ease=EASE_ORBIT_CRUISE),
            shapes=[
                shape_group(
                    "Vermilion Jewel Dot",
                    [
                        shape_ellipse((8.5, 8.5), name="Dot"),
                        shape_fill(SIGNAL_VERMILION, opacity=100, name="Vermilion Fill"),
                    ],
                ),
                shape_group(
                    "Vermilion Restrained Pulse",
                    [
                        shape_ellipse((26, 26), name="Beacon Halo"),
                        shape_gradient_fill(
                            color_stops=[(0.0, SIGNAL_VERMILION), (0.55, SIGNAL_VERMILION), (1.0, SIGNAL_VERMILION)],
                            opacity_stops=[(0.0, 0.62), (0.55, 0.22), (1.0, 0.0)],
                            start_pt=(0, 0),
                            end_pt=(13, 0),
                            grad_type=2,
                            name="Beacon Glow",
                        ),
                    ],
                    tr=transform_block(
                        for_group=True,
                        s=kf_scale([
                            (0, (78, 78), EASE_TENSION_OUT),
                            (30, (124, 124), EASE_BREATHE),
                            (60, (78, 78), EASE_TENSION_OUT),
                            (90, (124, 124), EASE_BREATHE),
                            (op, (78, 78), None),
                        ]),
                        o=kf_scalar([
                            (0, 48, EASE_TENSION_OUT),
                            (30, 96, EASE_BREATHE),
                            (60, 48, EASE_TENSION_OUT),
                            (90, 96, EASE_BREATHE),
                            (op, 48, None),
                        ]),
                    ),
                ),
            ],
        )
    )

    # Layer 2: Outer High-Responsiveness Dual-Arc Scanner (Cyan primary + Cobalt opposing arc)
    layers.append(
        shape_layer(
            ind=2,
            name="Dual-Arc Acoustic Scanner",
            op=op,
            pos=(cx, cy),
            shapes=[
                shape_group(
                    "Primary Glacial Cyan Arc",
                    [
                        shape_ellipse((316, 316), name="Scanner Ring A"),
                        shape_gradient_stroke(
                            color_stops=[(0.0, GLACIAL_CYAN), (0.65, PORCELAIN_ICE), (1.0, KLEIN_COBALT)],
                            start_pt=(0, -158),
                            end_pt=(0, 158),
                            width=3.0,
                            opacity=94,
                            name="Cyan Arc Stroke",
                        ),
                        shape_trim_path(
                            start=kf_scalar([
                                (0, 68, EASE_BREATHE),
                                (60, 62, EASE_BREATHE),
                                (op, 68, None),
                            ]),
                            end=static_prop(100),
                            offset=kf_continuous_rotation(op, 0, 360, segments=4, ease=EASE_ORBIT_CRUISE),
                        ),
                    ],
                ),
                shape_group(
                    "Counter Klein Cobalt Arc",
                    [
                        shape_ellipse((316, 316), name="Scanner Ring B"),
                        shape_stroke(KLEIN_COBALT, width=2.2, opacity=82, name="Cobalt Arc Stroke"),
                        shape_trim_path(
                            start=kf_scalar([
                                (0, 78, EASE_BREATHE),
                                (60, 72, EASE_BREATHE),
                                (op, 78, None),
                            ]),
                            end=static_prop(100),
                            offset=kf_continuous_rotation(op, 180, 360, segments=4, ease=EASE_ORBIT_CRUISE),
                        ),
                    ],
                ),
            ],
        )
    )

    # Layer 3: Central Attentive Core Pulse (2 crisp focused pulses per 120f loop)
    layers.append(
        shape_layer(
            ind=3,
            name="Attentive Core Nucleus",
            op=op,
            pos=(cx, cy),
            scale=kf_scale([
                (0, (94, 94), EASE_TENSION_OUT),
                (22, (108, 108), EASE_BREATHE),
                (60, (94, 94), EASE_TENSION_OUT),
                (82, (108, 108), EASE_BREATHE),
                (op, (94, 94), None),
            ]),
            shapes=[
                shape_group(
                    "Core Specular Center",
                    [
                        shape_ellipse((28, 28), name="Bright Core"),
                        shape_fill(PORCELAIN_ICE, opacity=96, name="Porcelain Core"),
                    ],
                ),
                shape_group(
                    "Core Cyan Shell",
                    [
                        shape_ellipse((68, 68), name="Cyan Shell"),
                        shape_gradient_fill(
                            color_stops=[(0.0, PORCELAIN_ICE), (0.48, GLACIAL_CYAN), (1.0, KLEIN_COBALT)],
                            opacity_stops=[(0.0, 0.96), (0.48, 0.88), (1.0, 0.78)],
                            start_pt=(0, 0),
                            end_pt=(34, 0),
                            grad_type=2,
                            name="Core Shell Grad",
                        ),
                    ],
                ),
                shape_group(
                    "Inner Crisp Ring",
                    [
                        shape_ellipse((82, 82), name="Core Framing Ring"),
                        shape_stroke(PORCELAIN_ICE, width=1.6, opacity=76, name="Core Ring Stroke"),
                    ],
                ),
            ],
        )
    )

    # Layers 4, 5, 6: 3 Phase-Staggered Concentric Acoustic Ripple Rings (0f, 40f, 80f)
    ripple_configs = [
        (4, "Acoustic Ripple 1 (Cyan)", 0, GLACIAL_CYAN, 88.0, 3.0, 1.1),
        (5, "Acoustic Ripple 2 (Cobalt)", 40, KLEIN_COBALT, 96.0, 3.3, 1.3),
        (6, "Acoustic Ripple 3 (Cyan)", 80, GLACIAL_CYAN, 86.0, 2.9, 1.1),
    ]
    for ind, r_name, phase_shift, color, peak_op, ws, we in ripple_configs:
        layers.append(
            _build_staggered_ripple_layer(
                ind=ind,
                name=r_name,
                op=op,
                cx=cx,
                cy=cy,
                color=color,
                phase_shift=phase_shift,
                d_min=86.0,
                d_max=304.0,
                w_start=ws,
                w_end=we,
                peak_opacity=peak_op,
            )
        )

    # Layer 7: Outer Deep Slate Precision Acoustic Dial (dashed micro-ticks)
    layers.append(
        shape_layer(
            ind=7,
            name="Acoustic Dial Ring",
            op=op,
            pos=(cx, cy),
            shapes=[
                shape_group(
                    "Dial Dashed Track",
                    [
                        shape_ellipse((316, 316), name="Dial Track"),
                        shape_stroke(DEEP_SLATE, width=1.2, opacity=44, dashes=(3, 13, 0), name="Dial Dashes"),
                    ],
                ),
                shape_group(
                    "Inner Reference Circle",
                    [
                        shape_ellipse((196, 196), name="Mid Dial"),
                        shape_stroke(DEEP_SLATE, width=0.9, opacity=22, name="Mid Dial Stroke"),
                    ],
                ),
            ],
        )
    )

    # Layer 8 (Bottom): Ambient Listening Field Glow
    layers.append(
        shape_layer(
            ind=8,
            name="Listening Ambient Glow",
            op=op,
            pos=(cx, cy),
            scale=kf_scale([
                (0, (92, 92), EASE_BREATHE),
                (30, (108, 108), EASE_BREATHE),
                (60, (92, 92), EASE_BREATHE),
                (90, (108, 108), EASE_BREATHE),
                (op, (92, 92), None),
            ]),
            opacity=kf_scalar([
                (0, 66, EASE_BREATHE),
                (30, 96, EASE_BREATHE),
                (60, 66, EASE_BREATHE),
                (90, 96, EASE_BREATHE),
                (op, 66, None),
            ]),
            shapes=[
                shape_group(
                    "Listening Aura",
                    [
                        shape_ellipse((260, 260), name="Aura"),
                        shape_gradient_fill(
                            color_stops=[(0.0, GLACIAL_CYAN), (0.50, KLEIN_COBALT), (1.0, KLEIN_COBALT)],
                            opacity_stops=[(0.0, 0.34), (0.50, 0.14), (1.0, 0.0)],
                            start_pt=(0, 0),
                            end_pt=(130, 0),
                            grad_type=2,
                            name="Listening Aura Grad",
                        ),
                    ],
                )
            ],
        )
    )

    return make_composition("vela_orb_listening", w, h, op, layers)


def build_vela_orb_speaking() -> dict[str, Any]:
    """
    3. vela_orb_speaking.json (400x400, 120f / 2.0s seamless loop)
    Harmonic Ribbon Voice Orb:
      - 5 phase-staggered sculptural harmonic capsule pillars (Klein Cobalt <-> Glacial Cyan)
        with expressive multi-syllable speech prosody
      - 2 opposing eccentric organic resonance membranes (liquid-glass vocal oscillation)
      - 2 counter-rotating precision outer halos (gradient Trim Path + fine acoustic dashes)
    """
    w, h, op = 400, 400, 120
    cx, cy = 200.0, 200.0
    layers: list[dict[str, Any]] = []
    ind = 1

    # Layers 1..5 (Top): 5 Phase-Staggered Harmonic Capsule Pillars
    # Sculpted prosody keyframes (frame, height, ease) — all seamlessly closed at t=0 == t=120!
    bar_specs = [
        {
            "name": "Harmonic Pillar 3 (Center Hero)",
            "x": 200.0,
            "width": 11.0,
            "colors": [(0.0, PORCELAIN_ICE), (0.35, GLACIAL_CYAN), (1.0, KLEIN_COBALT)],
            "heights": [
                (0, 56, EASE_TENSION_OUT),
                (18, 130, EASE_BREATHE),
                (40, 48, EASE_TENSION_OUT),
                (62, 118, EASE_BREATHE),
                (84, 62, EASE_TENSION_OUT),
                (102, 124, EASE_BREATHE),
                (op, 56, None),
            ],
            "sheen": True,
        },
        {
            "name": "Harmonic Pillar 2 (Inner Left)",
            "x": 175.0,
            "width": 10.0,
            "colors": [(0.0, GLACIAL_CYAN), (0.55, KLEIN_COBALT), (1.0, KLEIN_COBALT)],
            "heights": [
                (0, 88, EASE_BREATHE),
                (20, 42, EASE_TENSION_OUT),
                (42, 110, EASE_BREATHE),
                (68, 38, EASE_TENSION_OUT),
                (92, 102, EASE_BREATHE),
                (op, 88, None),
            ],
            "sheen": True,
        },
        {
            "name": "Harmonic Pillar 4 (Inner Right)",
            "x": 225.0,
            "width": 10.0,
            "colors": [(0.0, GLACIAL_CYAN), (0.45, GLACIAL_CYAN), (1.0, KLEIN_COBALT)],
            "heights": [
                (0, 46, EASE_TENSION_OUT),
                (24, 108, EASE_BREATHE),
                (50, 54, EASE_TENSION_OUT),
                (74, 114, EASE_BREATHE),
                (98, 40, EASE_BREATHE),
                (op, 46, None),
            ],
            "sheen": True,
        },
        {
            "name": "Harmonic Pillar 1 (Outer Left)",
            "x": 150.0,
            "width": 9.0,
            "colors": [(0.0, GLACIAL_CYAN), (1.0, KLEIN_COBALT)],
            "heights": [
                (0, 32, EASE_TENSION_OUT),
                (28, 76, EASE_BREATHE),
                (58, 26, EASE_TENSION_OUT),
                (88, 70, EASE_BREATHE),
                (op, 32, None),
            ],
            "sheen": False,
        },
        {
            "name": "Harmonic Pillar 5 (Outer Right)",
            "x": 250.0,
            "width": 9.0,
            "colors": [(0.0, GLACIAL_CYAN), (1.0, KLEIN_COBALT)],
            "heights": [
                (0, 62, EASE_BREATHE),
                (26, 26, EASE_TENSION_OUT),
                (54, 78, EASE_BREATHE),
                (84, 30, EASE_TENSION_OUT),
                (106, 72, EASE_BREATHE),
                (op, 62, None),
            ],
            "sheen": False,
        },
    ]

    for spec in bar_specs:
        bw = spec["width"]
        size_kfs = [(t, (bw, h_val), ease) for (t, h_val, ease) in spec["heights"]]
        groups = []
        if spec["sheen"]:
            sheen_kfs = [(t, (2.2, max(12.0, h_val * 0.56)), ease) for (t, h_val, ease) in spec["heights"]]
            groups.append(
                shape_group(
                    "Glass Sheen",
                    [
                        shape_rect(kf_point2d(sheen_kfs), radius=1.1, pos=(-1.6, 0), name="Sheen Pill"),
                        shape_fill(PORCELAIN_ICE, opacity=44, name="Sheen Fill"),
                    ],
                )
            )
        groups.append(
            shape_group(
                "Capsule Body",
                [
                    shape_rect(kf_point2d(size_kfs), radius=bw * 0.5, name="Capsule"),
                    shape_gradient_fill(
                        color_stops=spec["colors"],
                        start_pt=(0, -64),
                        end_pt=(0, 64),
                        grad_type=1,
                        opacity=96,
                        name="Capsule Grad",
                    ),
                ],
            )
        )
        layers.append(
            shape_layer(
                ind=ind,
                name=spec["name"],
                op=op,
                pos=(spec["x"], cy),
                shapes=groups,
            )
        )
        ind += 1

    # Layer 6: Central Sculptural Resonator Chamber Frame
    layers.append(
        shape_layer(
            ind=ind,
            name="Resonator Chamber Backing",
            op=op,
            pos=(cx, cy),
            scale=kf_scale([
                (0, (98, 98), EASE_BREATHE),
                (30, (103, 103), EASE_BREATHE),
                (60, (98, 98), EASE_BREATHE),
                (90, (103, 103), EASE_BREATHE),
                (op, (98, 98), None),
            ]),
            shapes=[
                shape_group(
                    "Chamber Rim",
                    [
                        shape_ellipse((184, 184), name="Chamber Circle"),
                        shape_gradient_stroke(
                            color_stops=[(0.0, GLACIAL_CYAN), (0.5, KLEIN_COBALT), (1.0, GLACIAL_CYAN)],
                            start_pt=(-92, -92),
                            end_pt=(92, 92),
                            width=1.8,
                            opacity=58,
                            name="Chamber Rim Grad",
                        ),
                    ],
                ),
                shape_group(
                    "Chamber Glass Tint",
                    [
                        shape_ellipse((182, 182), name="Chamber Fill Circle"),
                        shape_gradient_fill(
                            color_stops=[(0.0, DEEP_SLATE), (0.65, DEEP_SLATE), (1.0, KLEIN_COBALT)],
                            opacity_stops=[(0.0, 0.34), (0.65, 0.22), (1.0, 0.14)],
                            start_pt=(0, 0),
                            end_pt=(91, 0),
                            grad_type=2,
                            name="Chamber Fill Grad",
                        ),
                    ],
                ),
            ],
        )
    )
    ind += 1

    # Layer 7: Organic Resonance Membrane A (Cyan eccentric fluid halo)
    layers.append(
        shape_layer(
            ind=ind,
            name="Harmonic Membrane A (Cyan)",
            op=op,
            pos=(cx, cy),
            rot=kf_continuous_rotation(op, 0, 360, segments=2, ease=EASE_ORBIT_GENTLE),
            scale=kf_scale([
                (0, (96, 107), EASE_BREATHE),
                (30, (108, 95), EASE_BREATHE),
                (60, (96, 107), EASE_BREATHE),
                (90, (108, 95), EASE_BREATHE),
                (op, (96, 107), None),
            ]),
            shapes=[
                shape_group(
                    "Membrane A",
                    [
                        shape_ellipse((226, 206), name="Membrane Ellipse A"),
                        shape_stroke(GLACIAL_CYAN, width=2.0, opacity=52, name="Membrane A Stroke"),
                    ],
                )
            ],
        )
    )
    ind += 1

    # Layer 8: Organic Resonance Membrane B (Cobalt counter-rotating fluid halo)
    layers.append(
        shape_layer(
            ind=ind,
            name="Harmonic Membrane B (Cobalt)",
            op=op,
            pos=(cx, cy),
            rot=kf_continuous_rotation(op, 45, -360, segments=2, ease=EASE_ORBIT_GENTLE),
            scale=kf_scale([
                (0, (107, 95), EASE_BREATHE),
                (30, (95, 108), EASE_BREATHE),
                (60, (107, 95), EASE_BREATHE),
                (90, (95, 108), EASE_BREATHE),
                (op, (107, 95), None),
            ]),
            shapes=[
                shape_group(
                    "Membrane B",
                    [
                        shape_ellipse((212, 232), name="Membrane Ellipse B"),
                        shape_stroke(KLEIN_COBALT, width=2.2, opacity=48, name="Membrane B Stroke"),
                    ],
                )
            ],
        )
    )
    ind += 1

    # Layer 9: Outer Rotating Precision Halo A (Gradient Trim Path Ribbon)
    layers.append(
        shape_layer(
            ind=ind,
            name="Outer Luminous Ribbon Halo",
            op=op,
            pos=(cx, cy),
            shapes=[
                shape_group(
                    "Primary Speaking Arc",
                    [
                        shape_ellipse((298, 298), name="Outer Halo"),
                        shape_gradient_stroke(
                            color_stops=[(0.0, KLEIN_COBALT), (0.5, GLACIAL_CYAN), (1.0, PORCELAIN_ICE)],
                            start_pt=(-149, 0),
                            end_pt=(149, 0),
                            width=2.6,
                            opacity=88,
                            name="Halo Ribbon Stroke",
                        ),
                        shape_trim_path(
                            start=static_prop(0),
                            end=kf_scalar([
                                (0, 34, EASE_BREATHE),
                                (60, 56, EASE_BREATHE),
                                (op, 34, None),
                            ]),
                            offset=kf_continuous_rotation(op, 0, 360, segments=2, ease=EASE_ORBIT_CRUISE),
                        ),
                    ],
                ),
                shape_group(
                    "Opposing Speaking Arc",
                    [
                        shape_ellipse((298, 298), name="Outer Halo 2"),
                        shape_stroke(KLEIN_COBALT, width=1.8, opacity=64, name="Halo Arc 2 Stroke"),
                        shape_trim_path(
                            start=static_prop(0),
                            end=kf_scalar([
                                (0, 22, EASE_BREATHE),
                                (60, 36, EASE_BREATHE),
                                (op, 22, None),
                            ]),
                            offset=kf_continuous_rotation(op, 180, 360, segments=2, ease=EASE_ORBIT_CRUISE),
                        ),
                    ],
                ),
            ],
        )
    )
    ind += 1

    # Layer 10: Counter-Rotating Dashed Acoustic Ring
    layers.append(
        shape_layer(
            ind=ind,
            name="Counter-Rotating Acoustic Scale",
            op=op,
            pos=(cx, cy),
            rot=kf_continuous_rotation(op, 0, -360, segments=2, ease=EASE_ORBIT_GENTLE),
            shapes=[
                shape_group(
                    "Dashed Scale",
                    [
                        shape_ellipse((268, 268), name="Scale Circle"),
                        shape_stroke(PORCELAIN_ICE, width=1.2, opacity=34, dashes=(5, 11, 0), name="Scale Dashes"),
                    ],
                )
            ],
        )
    )
    ind += 1

    # Layer 11 (Bottom): Resonant Ambient Aura
    layers.append(
        shape_layer(
            ind=ind,
            name="Speaking Ambient Resonance",
            op=op,
            pos=(cx, cy),
            scale=kf_scale([
                (0, (94, 94), EASE_BREATHE),
                (30, (108, 108), EASE_BREATHE),
                (60, (96, 96), EASE_BREATHE),
                (90, (106, 106), EASE_BREATHE),
                (op, (94, 94), None),
            ]),
            shapes=[
                shape_group(
                    "Ambient Field",
                    [
                        shape_ellipse((340, 340), name="Field Circle"),
                        shape_gradient_fill(
                            color_stops=[(0.0, KLEIN_COBALT), (0.48, GLACIAL_CYAN), (1.0, KLEIN_COBALT)],
                            opacity_stops=[(0.0, 0.30), (0.48, 0.12), (1.0, 0.0)],
                            start_pt=(0, 0),
                            end_pt=(170, 0),
                            grad_type=2,
                            name="Field Grad",
                        ),
                    ],
                )
            ],
        )
    )

    return make_composition("vela_orb_speaking", w, h, op, layers)


def build_vela_memory_pulse() -> dict[str, Any]:
    """
    4. vela_memory_pulse.json (280x280, 150f / 2.5s seamless loop)
    Memory Constellation Crystallization:
      - 5 architectural star nodes arranged in a refined Vela sail constellation
      - 6 fine filaments illuminating sequentially via Trim Paths (Cobalt -> Glacial Cyan)
      - Each node blooms with expanding Klein Cobalt / Glacial Cyan crystallization ripples
      - Quiet Deep Slate astrolabe frame & persistent ghost star-map skeleton
    """
    w, h, op = 280, 280, 150
    cx, cy = 140.0, 140.0

    # Sculptural 5-node Vela Sail Constellation coordinates
    nodes = [
        {"pos": (88.0, 96.0), "color": KLEIN_COBALT, "core_d": 8.0, "t_fire": 8, "hero": False},
        {"pos": (182.0, 68.0), "color": GLACIAL_CYAN, "core_d": 8.0, "t_fire": 26, "hero": False},
        {"pos": (144.0, 142.0), "color": GLACIAL_CYAN, "core_d": 10.5, "t_fire": 46, "hero": True},
        {"pos": (82.0, 192.0), "color": KLEIN_COBALT, "core_d": 7.5, "t_fire": 66, "hero": False},
        {"pos": (200.0, 198.0), "color": GLACIAL_CYAN, "core_d": 8.0, "t_fire": 86, "hero": False},
    ]

    # 6 constellation edges (from_idx, to_idx, t_start_draw, t_full_draw, t_fade_start, t_fade_end)
    edges = [
        (0, 1, 10, 38, 108, 142),
        (0, 2, 16, 46, 110, 144),
        (1, 2, 28, 56, 114, 144),
        (2, 3, 48, 76, 118, 146),
        (2, 4, 54, 84, 120, 146),
        (3, 4, 70, 98, 124, 148),
    ]

    layers: list[dict[str, Any]] = []
    ind = 1

    # Top layers: 5 Star Nodes (Nucleus + Expanding Ripple + Soft Glow)
    for n_idx, nd in enumerate(nodes):
        nx, ny = nd["pos"]
        tf = nd["t_fire"]
        t_peak = tf + 16
        t_settle = tf + 42
        col = nd["color"]
        cd = nd["core_d"]

        # Star core + optional 4-point diamond glint on central Hero memory crystal
        node_groups = []
        if nd["hero"]:
            node_groups.append(
                shape_group(
                    "Central Crystal Glint",
                    [
                        shape_polystar(
                            points=4,
                            outer_r=15.0,
                            inner_r=3.2,
                            rotation=kf_scalar([
                                (0, 0, EASE_BREATHE),
                                (tf, 0, EASE_TENSION_OUT),
                                (t_settle, 90, EASE_BREATHE),
                                (op, 90, None),  # 4-point star is 90-deg symmetric!
                            ]),
                            name="Hero Spark",
                        ),
                        shape_fill(PORCELAIN_ICE, opacity=92, name="Hero Spark Fill"),
                    ],
                    tr=transform_block(
                        for_group=True,
                        s=kf_scale([
                            (0, (68, 68), EASE_BREATHE),
                            (tf, (68, 68), EASE_MICRO_SPRING),
                            (t_peak, (122, 122), EASE_BREATHE),
                            (t_settle, (82, 82), EASE_BREATHE),
                            (op, (68, 68), None),
                        ]),
                    ),
                )
            )

        node_groups.append(
            shape_group(
                "Star Nucleus",
                [
                    shape_ellipse((cd, cd), name="Node Core"),
                    shape_fill(PORCELAIN_ICE, opacity=100, name="Core White"),
                ],
                tr=transform_block(
                    for_group=True,
                    s=kf_scale([
                        (0, (86, 86), EASE_BREATHE),
                        (tf, (86, 86), EASE_SPRING),
                        (t_peak, (132, 132), EASE_BREATHE),
                        (t_settle, (96, 96), EASE_BREATHE),
                        (op, (86, 86), None),
                    ]),
                ),
            )
        )

        node_groups.append(
            shape_group(
                "Star Halo Glow",
                [
                    shape_ellipse((32 if not nd["hero"] else 46, 32 if not nd["hero"] else 46), name="Node Glow"),
                    shape_gradient_fill(
                        color_stops=[(0.0, col), (0.55, KLEIN_COBALT), (1.0, KLEIN_COBALT)],
                        opacity_stops=[(0.0, 0.72), (0.55, 0.24), (1.0, 0.0)],
                        start_pt=(0, 0),
                        end_pt=(16 if not nd["hero"] else 23, 0),
                        grad_type=2,
                        name="Node Glow Grad",
                    ),
                ],
                tr=transform_block(
                    for_group=True,
                    s=kf_scale([
                        (0, (74, 74), EASE_BREATHE),
                        (tf, (74, 74), EASE_TENSION_OUT),
                        (t_peak, (128, 128), EASE_BREATHE),
                        (t_settle, (88, 88), EASE_BREATHE),
                        (op, (74, 74), None),
                    ]),
                    o=kf_scalar([
                        (0, 48, EASE_BREATHE),
                        (tf, 48, EASE_TENSION_OUT),
                        (t_peak, 100, EASE_BREATHE),
                        (t_settle, 62, EASE_BREATHE),
                        (op, 48, None),
                    ]),
                ),
            )
        )

        # Expanding Memory Crystallization Ripple Ring
        r_end = min(op - 4, tf + 52)
        r_max = 52.0 if nd["hero"] else 40.0
        node_groups.append(
            shape_group(
                "Crystallization Ripple",
                [
                    shape_ellipse(
                        kf_point2d([
                            (0, (10, 10), EASE_BREATHE),
                            (tf, (10, 10), EASE_EXPO_OUT),
                            (r_end, (r_max, r_max), EASE_BREATHE),
                            (op - 2, (10, 10), EASE_BREATHE),
                            (op, (10, 10), None),
                        ]),
                        name="Ripple Circle",
                    ),
                    shape_stroke(
                        col,
                        width=kf_scalar([
                            (0, 2.2, EASE_BREATHE),
                            (tf, 2.2, EASE_EXPO_OUT),
                            (r_end, 0.6, EASE_BREATHE),
                            (op - 2, 2.2, EASE_BREATHE),
                            (op, 2.2, None),
                        ]),
                        opacity=kf_scalar([
                            (0, 0, EASE_BREATHE),
                            (tf, 0, EASE_TENSION_OUT),
                            (tf + 7, 84, EASE_BREATHE),
                            (r_end, 0, EASE_BREATHE),
                            (op, 0, None),
                        ]),
                        name="Ripple Stroke",
                    ),
                ],
            )
        )

        layers.append(
            shape_layer(
                ind=ind,
                name=f"Memory Star Node {n_idx + 1}",
                op=op,
                pos=(nx, ny),
                shapes=node_groups,
            )
        )
        ind += 1

    # Middle layers: 6 Luminous Trim-Path Synapse Filaments
    for e_idx, (i0, i1, t_s, t_f, t_out0, t_out1) in enumerate(edges):
        p0 = nodes[i0]["pos"]
        p1 = nodes[i1]["pos"]
        layers.append(
            shape_layer(
                ind=ind,
                name=f"Constellation Filament {e_idx + 1}",
                op=op,
                pos=(0, 0),
                shapes=[
                    shape_group(
                        "Luminous Edge",
                        [
                            shape_path_line(p0, p1, name="Edge Path"),
                            shape_gradient_stroke(
                                color_stops=[(0.0, KLEIN_COBALT), (0.55, GLACIAL_CYAN), (1.0, PORCELAIN_ICE)],
                                start_pt=p0,
                                end_pt=p1,
                                width=2.0,
                                opacity=kf_scalar([
                                    (0, 0, EASE_BREATHE),
                                    (t_s, 0, EASE_TENSION_OUT),
                                    (t_s + 8, 90, EASE_BREATHE),
                                    (t_out0, 82, EASE_BREATHE),
                                    (t_out1, 0, EASE_BREATHE),
                                    (op, 0, None),
                                ]),
                                name="Filament Grad",
                            ),
                            shape_trim_path(
                                start=kf_scalar([
                                    (0, 0, EASE_BREATHE),
                                    (t_out0, 0, EASE_TENSION_IN),
                                    (t_out1, 100, EASE_BREATHE),
                                    (op - 1, 0, EASE_BREATHE),
                                    (op, 0, None),
                                ]),
                                end=kf_scalar([
                                    (0, 0, EASE_BREATHE),
                                    (t_s, 0, EASE_TENSION_OUT),
                                    (t_f, 100, EASE_BREATHE),
                                    (t_out1, 100, EASE_BREATHE),
                                    (op - 1, 0, EASE_BREATHE),
                                    (op, 0, None),
                                ]),
                                offset=static_prop(0),
                            ),
                        ],
                    )
                ],
            )
        )
        ind += 1

    # Ghost Skeleton Layer (always softly visible for poised constellation continuity)
    ghost_groups = [
        shape_group(
            f"Ghost Edge {e_idx + 1}",
            [
                shape_path_line(nodes[i0]["pos"], nodes[i1]["pos"], name="Ghost Path"),
                shape_stroke(KLEIN_COBALT, width=1.1, opacity=28, name="Ghost Stroke"),
            ],
        )
        for e_idx, (i0, i1, *_rest) in enumerate(edges)
    ]
    layers.append(
        shape_layer(
            ind=ind,
            name="Constellation Ghost Skeleton",
            op=op,
            pos=(0, 0),
            shapes=ghost_groups,
        )
    )
    ind += 1

    # Bottom Layer: Quiet Astrolabe Observatory Frame + Ambient Core Glow
    layers.append(
        shape_layer(
            ind=ind,
            name="Astrolabe Frame & Ambient",
            op=op,
            pos=(cx, cy),
            shapes=[
                shape_group(
                    "Observatory Hairline Ring",
                    [
                        shape_ellipse((232, 232), name="Outer Astrolabe"),
                        shape_stroke(DEEP_SLATE, width=1.1, opacity=58, dashes=(4, 10, 0), name="Astrolabe Stroke"),
                    ],
                    tr=transform_block(
                        for_group=True,
                        r=kf_continuous_rotation(op, 0, 360, segments=2, ease=EASE_ORBIT_GENTLE),
                    ),
                ),
                shape_group(
                    "Observatory Ice Whisper",
                    [
                        shape_ellipse((232, 232), name="Outer Astrolabe Whisper"),
                        shape_stroke(PORCELAIN_ICE, width=0.9, opacity=18, dashes=(4, 10, 0), name="Whisper Stroke"),
                    ],
                    tr=transform_block(
                        for_group=True,
                        r=kf_continuous_rotation(op, 0, 360, segments=2, ease=EASE_ORBIT_GENTLE),
                    ),
                ),
                shape_group(
                    "Memory Nebula Glow",
                    [
                        shape_ellipse((210, 210), name="Nebula"),
                        shape_gradient_fill(
                            color_stops=[(0.0, KLEIN_COBALT), (0.55, GLACIAL_CYAN), (1.0, KLEIN_COBALT)],
                            opacity_stops=[(0.0, 0.22), (0.55, 0.08), (1.0, 0.0)],
                            start_pt=(0, 0),
                            end_pt=(105, 0),
                            grad_type=2,
                            name="Nebula Grad",
                        ),
                    ],
                    tr=transform_block(
                        for_group=True,
                        s=kf_scale([
                            (0, (92, 92), EASE_BREATHE),
                            (62, (108, 108), EASE_BREATHE),
                            (op, (92, 92), None),
                        ]),
                    ),
                ),
            ],
        )
    )

    return make_composition("vela_memory_pulse", w, h, op, layers)


def build_vela_streak_spark() -> dict[str, Any]:
    """
    5. vela_streak_spark.json (240x240, 120f / 2.0s seamless loop)
    Architectural Geometric Starburst Celebration (Zero Confetti):
      - 8 precision radial rays (4 cardinal Jade-Porcelain major rays + 4 diagonal Porcelain-Cyan minor rays)
        blooming cleanly from inside out via Trim Paths
      - Dual concentric elastic rings: Jade Mint (#22C58B) + Porcelain Ice (#F5F6FA)
      - Central 4-point architectural star gem rotating 90 deg seamlessly
      - 4 corner diamond micro-stars with staggered breathing glints
    """
    w, h, op = 240, 240, 120
    cx, cy = 120.0, 120.0
    layers: list[dict[str, Any]] = []
    ind = 1

    # Layer 1 (Top): Central Sculptural 4-Point Architectural Star Gem
    layers.append(
        shape_layer(
            ind=ind,
            name="Central Achievement Gem",
            op=op,
            pos=(cx, cy),
            rot=kf_scalar([
                (0, 0, EASE_TENSION_OUT),
                (56, 90, EASE_BREATHE),
                (op, 90, None),  # 4-point star is 90-deg rotationally symmetric -> seamless!
            ]),
            scale=kf_scale([
                (0, (82, 82), EASE_SPRING),
                (26, (118, 118), EASE_BREATHE),
                (64, (96, 96), EASE_BREATHE),
                (op, (82, 82), None),
            ]),
            shapes=[
                shape_group(
                    "Porcelain 4-Point Star",
                    [
                        shape_polystar(points=4, outer_r=22.0, inner_r=6.8, name="Gem Star"),
                        shape_fill(PORCELAIN_ICE, opacity=100, name="Gem Fill"),
                    ],
                ),
                shape_group(
                    "Jade Core Accent",
                    [
                        shape_polystar(points=4, outer_r=28.0, inner_r=9.0, name="Gem Jade Halo"),
                        shape_stroke(JADE_MINT, width=1.6, opacity=74, name="Gem Stroke"),
                    ],
                ),
            ],
        )
    )
    ind += 1

    # Layer 2: 4 Architectural Diamond Micro-Stars (staggered graceful breathing twinkle)
    micro_stars = [
        ((48.0, 46.0), PORCELAIN_ICE, 8.5, 2.4, 14),
        ((194.0, 52.0), JADE_MINT, 7.8, 2.2, 34),
        ((188.0, 192.0), PORCELAIN_ICE, 8.5, 2.4, 54),
        ((46.0, 186.0), GLACIAL_CYAN, 7.2, 2.1, 74),
    ]
    for m_idx, ((mx, my), m_col, m_or, m_ir, t_peak) in enumerate(micro_stars):
        # Smooth periodic breathing wave centered around t_peak
        phase = (0.5 - t_peak / float(op)) % 1.0
        scale_prop = sample_cosine_wave_prop(op, 54.0, 116.0, cycles=1, phase=phase)
        # Convert 1D scale values into 3D scale keyframes cleanly
        s_kfs = []
        for kf in scale_prop["k"]:
            v = kf["s"][0]
            if "o" in kf:
                ease = ((kf["o"]["x"][0], kf["o"]["y"][0]), (kf["i"]["x"][0], kf["i"]["y"][0]))
                s_kfs.append((kf["t"], (v, v), ease))
            else:
                s_kfs.append((kf["t"], (v, v), None))

        op_prop = sample_cosine_wave_prop(op, 34.0, 96.0, cycles=1, phase=phase)
        layers.append(
            shape_layer(
                ind=ind,
                name=f"Diamond Micro-Star {m_idx + 1}",
                op=op,
                pos=(mx, my),
                scale=kf_scale(s_kfs),
                opacity=op_prop,
                shapes=[
                    shape_group(
                        "Diamond Star",
                        [
                            shape_polystar(points=4, outer_r=m_or, inner_r=m_ir, name="Diamond"),
                            shape_fill(m_col, opacity=100, name="Diamond Fill"),
                        ],
                    )
                ],
            )
        )
        ind += 1

    # Layer 6: Precision 8-Ray Geometric Starburst (4 Major Cardinal + 4 Minor Diagonal via Trim Paths)
    major_ray_groups = []
    for deg in (0, 90, 180, 270):
        rad = math.radians(deg)
        p_in = (34.0 * math.cos(rad), 34.0 * math.sin(rad))
        p_out = (96.0 * math.cos(rad), 96.0 * math.sin(rad))
        major_ray_groups.append(
            shape_group(
                f"Major Ray {deg}deg",
                [
                    shape_path_line(p_in, p_out, name="Major Ray Path"),
                    shape_gradient_stroke(
                        color_stops=[(0.0, JADE_MINT), (0.6, PORCELAIN_ICE), (1.0, PORCELAIN_ICE)],
                        start_pt=p_in,
                        end_pt=p_out,
                        width=2.8,
                        opacity=kf_scalar([
                            (0, 0, EASE_BREATHE),
                            (8, 0, EASE_TENSION_OUT),
                            (20, 98, EASE_BREATHE),
                            (74, 82, EASE_BREATHE),
                            (96, 0, EASE_BREATHE),
                            (op, 0, None),
                        ]),
                        name="Major Ray Stroke",
                    ),
                    shape_trim_path(
                        start=kf_scalar([
                            (0, 0, EASE_BREATHE),
                            (18, 0, EASE_TENSION_IN),
                            (88, 100, EASE_BREATHE),
                            (114, 0, EASE_BREATHE),
                            (op, 0, None),
                        ]),
                        end=kf_scalar([
                            (0, 0, EASE_BREATHE),
                            (8, 0, EASE_EXPO_OUT),
                            (44, 100, EASE_BREATHE),
                            (92, 100, EASE_BREATHE),
                            (114, 0, EASE_BREATHE),
                            (op, 0, None),
                        ]),
                        offset=static_prop(0),
                    ),
                ],
            )
        )
    layers.append(
        shape_layer(
            ind=ind,
            name="Starburst Major Rays (Cardinal)",
            op=op,
            pos=(cx, cy),
            shapes=major_ray_groups,
        )
    )
    ind += 1

    minor_ray_groups = []
    for deg in (45, 135, 225, 315):
        rad = math.radians(deg)
        p_in = (40.0 * math.cos(rad), 40.0 * math.sin(rad))
        p_out = (84.0 * math.cos(rad), 84.0 * math.sin(rad))
        minor_ray_groups.append(
            shape_group(
                f"Minor Ray {deg}deg",
                [
                    shape_path_line(p_in, p_out, name="Minor Ray Path"),
                    shape_gradient_stroke(
                        color_stops=[(0.0, GLACIAL_CYAN), (0.55, PORCELAIN_ICE), (1.0, JADE_MINT)],
                        start_pt=p_in,
                        end_pt=p_out,
                        width=1.8,
                        opacity=kf_scalar([
                            (0, 0, EASE_BREATHE),
                            (16, 0, EASE_TENSION_OUT),
                            (28, 86, EASE_BREATHE),
                            (82, 70, EASE_BREATHE),
                            (104, 0, EASE_BREATHE),
                            (op, 0, None),
                        ]),
                        name="Minor Ray Stroke",
                    ),
                    shape_trim_path(
                        start=kf_scalar([
                            (0, 0, EASE_BREATHE),
                            (28, 0, EASE_TENSION_IN),
                            (98, 100, EASE_BREATHE),
                            (116, 0, EASE_BREATHE),
                            (op, 0, None),
                        ]),
                        end=kf_scalar([
                            (0, 0, EASE_BREATHE),
                            (16, 0, EASE_EXPO_OUT),
                            (54, 100, EASE_BREATHE),
                            (100, 100, EASE_BREATHE),
                            (116, 0, EASE_BREATHE),
                            (op, 0, None),
                        ]),
                        offset=static_prop(0),
                    ),
                ],
            )
        )
    layers.append(
        shape_layer(
            ind=ind,
            name="Starburst Minor Rays (Diagonal)",
            op=op,
            pos=(cx, cy),
            shapes=minor_ray_groups,
        )
    )
    ind += 1

    # Layer 8: Primary Jade Mint Elastic Ring
    layers.append(
        shape_layer(
            ind=ind,
            name="Jade Mint Elastic Ring",
            op=op,
            pos=(cx, cy),
            scale=kf_scale([
                (0, (74, 74), EASE_SPRING),
                (30, (112, 112), EASE_BREATHE),
                (70, (96, 96), EASE_BREATHE),
                (op, (74, 74), None),
            ]),
            opacity=kf_scalar([
                (0, 42, EASE_TENSION_OUT),
                (28, 100, EASE_BREATHE),
                (78, 76, EASE_BREATHE),
                (op, 42, None),
            ]),
            shapes=[
                shape_group(
                    "Jade Ring",
                    [
                        shape_ellipse((82, 82), name="Jade Circle"),
                        shape_stroke(JADE_MINT, width=3.0, opacity=100, name="Jade Stroke"),
                    ],
                )
            ],
        )
    )
    ind += 1

    # Layer 9: Secondary Porcelain Ice Expanding Shimmer Ring
    layers.append(
        shape_layer(
            ind=ind,
            name="Porcelain Ice Shimmer Ring",
            op=op,
            pos=(cx, cy),
            scale=kf_scale([
                (0, (62, 62), EASE_BREATHE),
                (12, (62, 62), EASE_EXPO_OUT),
                (92, (124, 124), EASE_BREATHE),
                (112, (62, 62), EASE_BREATHE),
                (op, (62, 62), None),
            ]),
            opacity=kf_scalar([
                (0, 0, EASE_BREATHE),
                (12, 0, EASE_TENSION_OUT),
                (26, 86, EASE_BREATHE),
                (92, 0, EASE_BREATHE),
                (op, 0, None),
            ]),
            shapes=[
                shape_group(
                    "Porcelain Ring",
                    [
                        shape_ellipse((116, 116), name="Porcelain Circle"),
                        shape_stroke(PORCELAIN_ICE, width=1.8, opacity=100, name="Porcelain Stroke"),
                    ],
                )
            ],
        )
    )
    ind += 1

    # Layer 10 (Bottom): Jade Mint Ambient Celebration Bloom
    layers.append(
        shape_layer(
            ind=ind,
            name="Jade Ambient Bloom",
            op=op,
            pos=(cx, cy),
            scale=kf_scale([
                (0, (78, 78), EASE_TENSION_OUT),
                (34, (112, 112), EASE_BREATHE),
                (op, (78, 78), None),
            ]),
            opacity=kf_scalar([
                (0, 48, EASE_TENSION_OUT),
                (34, 96, EASE_BREATHE),
                (op, 48, None),
            ]),
            shapes=[
                shape_group(
                    "Jade Glow",
                    [
                        shape_ellipse((188, 188), name="Glow Circle"),
                        shape_gradient_fill(
                            color_stops=[(0.0, JADE_MINT), (0.50, JADE_MINT), (1.0, GLACIAL_CYAN)],
                            opacity_stops=[(0.0, 0.36), (0.50, 0.14), (1.0, 0.0)],
                            start_pt=(0, 0),
                            end_pt=(94, 0),
                            grad_type=2,
                            name="Jade Bloom Grad",
                        ),
                    ],
                )
            ],
        )
    )

    return make_composition("vela_streak_spark", w, h, op, layers)


def build_vela_wave_ribbon() -> dict[str, Any]:
    """
    6. vela_wave_ribbon.json (320x80, 90f / 1.5s seamless loop)
    Minimalist Horizontal Acoustic Wave Ribbon:
      - 11 ultra-fine rounded capsule vertical bars (width 4.5px, pitch 20px)
      - Smooth Glacial Cyan (#5CE1E6) -> Klein Electric Cobalt (#2E6BFF) gradient progression
      - Traveling harmonic wave with bell-curve spatial amplitude envelope
      - Exact Hermite cubic-Bezier C1 loop continuity + synchronized subtle luminance shimmer
    """
    w, h, op = 320, 80, 90
    cy = 40.0
    num_bars = 11
    pitch = 20.0
    bar_w = 4.6
    x_start = (w - (num_bars - 1) * pitch) / 2.0  # 60.0 -> 260.0

    layers: list[dict[str, Any]] = []
    ind = 1

    for i in range(num_bars):
        u_pos = i / float(num_bars - 1)  # 0.0 (left) .. 1.0 (right)
        bx = x_start + i * pitch

        # Smooth bell-curve envelope peaking at center bar (i=5)
        dist_center = abs(u_pos - 0.5) * 2.0  # 0 at center, 1 at edges
        envelope = 0.5 * (1.0 + math.cos(math.pi * dist_center * 0.85))

        min_h = 8.0 + 4.0 * envelope       # ~8.9px at edges, 12px at center
        max_h = 22.0 + 42.0 * envelope     # ~31px at edges, 64px at center

        # Smooth Glacial Cyan -> Klein Cobalt progression across the ribbon
        bar_col = lerp_color(GLACIAL_CYAN, KLEIN_COBALT, u_pos)
        # Subtle Porcelain Ice tint right at center crest for depth
        if i in (4, 5, 6):
            crest_mix = 0.16 if i == 5 else 0.08
            bar_col = lerp_color(bar_col, PORCELAIN_ICE, crest_mix)

        # Traveling wave phase (~1.65 crests across 11 bars -> expressive silk undulation at every frame)
        phase = (-i * 0.165) % 1.0

        size_prop = sample_cosine_wave_prop(
            op=op,
            min_val=min_h,
            max_val=max_h,
            cycles=1,
            phase=phase,
            as_2d_with_fixed_x=bar_w,
        )
        opacity_prop = sample_cosine_wave_prop(
            op=op,
            min_val=56.0,
            max_val=100.0,
            cycles=1,
            phase=phase,
        )

        layers.append(
            shape_layer(
                ind=ind,
                name=f"Wave Bar {i + 1:02d}",
                op=op,
                pos=(bx, cy),
                opacity=opacity_prop,
                shapes=[
                    shape_group(
                        "Wave Capsule",
                        [
                            shape_rect(size_prop, radius=bar_w * 0.5, name="Bar Pill"),
                            shape_fill(bar_col, opacity=100, name="Bar Fill"),
                        ],
                    )
                ],
            )
        )
        ind += 1

    # Bottom Layer: Ultra-Fine Horizon Reference Axis
    layers.append(
        shape_layer(
            ind=ind,
            name="Horizon Hairline Axis",
            op=op,
            pos=(0, 0),
            shapes=[
                shape_group(
                    "Axis Line",
                    [
                        shape_path_line((40, cy), (280, cy), name="Axis"),
                        shape_stroke(DEEP_SLATE, width=0.8, opacity=22, name="Axis Stroke"),
                    ],
                )
            ],
        )
    )

    return make_composition("vela_wave_ribbon", w, h, op, layers)


def build_vela_empty_orbit() -> dict[str, Any]:
    """
    7. vela_empty_orbit.json (280x280, 240f / 4.0s seamless loop)
    Empty-State Minimalist Orbital Sculpture:
      - 2 slow counter-rotating ultra-fine dashed orbits (Deep Slate outer + Klein Cobalt inner)
      - Delicate Glacial Cyan orbital arc glint + tiny Porcelain satellite whisper
      - Matte frosted luminous pearl levitating gently in quiet negative space
      - Soft inverse-coupled grounding shadow reflecting levitation altitude
    """
    w, h, op = 280, 280, 240
    cx, cy = 140.0, 140.0
    layers: list[dict[str, Any]] = []
    ind = 1

    # Layer 1 (Top): Levitating Matte Frosted Pearl (silky zero-gravity oval drift)
    layers.append(
        shape_layer(
            ind=ind,
            name="Levitating Matte Pearl",
            op=op,
            pos=kf_elliptical_orbit(cx, cy, 4.0, 8.0, 12.0, op, clockwise=True, start_quadrant=3, ease=EASE_ORBIT_GENTLE),
            shapes=[
                shape_group(
                    "Matte Specular Highlight",
                    [
                        shape_ellipse((18, 18), pos=(-6.5, -6.5), name="Soft Specular"),
                        shape_gradient_fill(
                            color_stops=[(0.0, PORCELAIN_ICE), (0.65, PORCELAIN_ICE), (1.0, GLACIAL_CYAN)],
                            opacity_stops=[(0.0, 0.72), (0.65, 0.25), (1.0, 0.0)],
                            start_pt=(-6.5, -6.5),
                            end_pt=(2.5, -6.5),
                            grad_type=2,
                            name="Matte Specular Grad",
                        ),
                    ],
                ),
                shape_group(
                    "Pearl Rim",
                    [
                        shape_ellipse((46, 46), name="Pearl Rim Circle"),
                        shape_stroke(PORCELAIN_ICE, width=1.1, opacity=58, name="Pearl Rim Stroke"),
                    ],
                ),
                shape_group(
                    "Matte Pearl Body",
                    [
                        shape_ellipse((45, 45), name="Pearl Sphere"),
                        shape_gradient_fill(
                            color_stops=[(0.0, PORCELAIN_ICE), (0.58, GLACIAL_CYAN), (1.0, KLEIN_COBALT)],
                            opacity_stops=[(0.0, 0.94), (0.58, 0.74), (1.0, 0.62)],
                            start_pt=(-7, -7),
                            end_pt=(23, 6),
                            grad_type=2,
                            name="Matte Sphere Grad",
                        ),
                    ],
                ),
                shape_group(
                    "Pearl Soft Halo",
                    [
                        shape_ellipse((84, 84), name="Pearl Halo"),
                        shape_gradient_fill(
                            color_stops=[(0.0, GLACIAL_CYAN), (0.55, KLEIN_COBALT), (1.0, KLEIN_COBALT)],
                            opacity_stops=[(0.0, 0.30), (0.55, 0.10), (1.0, 0.0)],
                            start_pt=(0, 0),
                            end_pt=(42, 0),
                            grad_type=2,
                            name="Pearl Halo Grad",
                        ),
                    ],
                ),
            ],
        )
    )
    ind += 1

    # Layer 2: Inner Counter-Orbit Micro-Dot (riding cleanly on inner r=74 circle)
    layers.append(
        shape_layer(
            ind=ind,
            name="Inner Orbit Whisper Dot",
            op=op,
            pos=kf_elliptical_orbit(cx, cy, 74, 74, 0.0, op, clockwise=True, start_quadrant=1, ease=EASE_ORBIT_GENTLE),
            shapes=[
                shape_group(
                    "Micro Dot",
                    [
                        shape_ellipse((4.5, 4.5), name="Dot"),
                        shape_fill(PORCELAIN_ICE, opacity=82, name="Dot Fill"),
                    ],
                ),
                shape_group(
                    "Micro Dot Glow",
                    [
                        shape_ellipse((13, 13), name="Dot Halo"),
                        shape_gradient_fill(
                            color_stops=[(0.0, GLACIAL_CYAN), (1.0, GLACIAL_CYAN)],
                            opacity_stops=[(0.0, 0.42), (1.0, 0.0)],
                            start_pt=(0, 0),
                            end_pt=(6.5, 0),
                            grad_type=2,
                            name="Dot Halo Grad",
                        ),
                    ],
                ),
            ],
        )
    )
    ind += 1

    # Layer 3: Inner Dashed Orbital Ring (Slow Clockwise +360 deg)
    layers.append(
        shape_layer(
            ind=ind,
            name="Inner Dashed Orbit (Clockwise)",
            op=op,
            pos=(cx, cy),
            rot=kf_continuous_rotation(op, 0, 360, segments=2, ease=EASE_ORBIT_GENTLE),
            shapes=[
                shape_group(
                    "Inner Dashed Circle",
                    [
                        shape_ellipse((148, 148), name="Inner Orbit"),
                        shape_stroke(KLEIN_COBALT, width=1.2, opacity=64, dashes=(3.5, 9.5, 0), name="Inner Dashes"),
                    ],
                )
            ],
        )
    )
    ind += 1

    # Layer 4: Outer Dashed Orbital Ring (Slow Counter-Clockwise -360 deg) + Subtle Cyan Arc Accent
    layers.append(
        shape_layer(
            ind=ind,
            name="Outer Dashed Orbit (Counter-Clockwise)",
            op=op,
            pos=(cx, cy),
            shapes=[
                shape_group(
                    "Outer Cyan Glint Arc",
                    [
                        shape_ellipse((214, 214), name="Outer Arc Circle"),
                        shape_stroke(GLACIAL_CYAN, width=1.8, opacity=76, name="Glint Stroke"),
                        shape_trim_path(
                            start=static_prop(0),
                            end=kf_scalar([
                                (0, 12, EASE_BREATHE),
                                (120, 20, EASE_BREATHE),
                                (op, 12, None),
                            ]),
                            offset=kf_continuous_rotation(op, 25, -360, segments=2, ease=EASE_ORBIT_GENTLE),
                        ),
                    ],
                ),
                shape_group(
                    "Outer Dashed Whisper",
                    [
                        shape_ellipse((214, 214), name="Outer Orbit Whisper"),
                        shape_stroke(PORCELAIN_ICE, width=1.0, opacity=24, dashes=(5.5, 11.5, 0), name="Whisper Dashes"),
                    ],
                    tr=transform_block(
                        for_group=True,
                        r=kf_continuous_rotation(op, 0, -360, segments=2, ease=EASE_ORBIT_GENTLE),
                    ),
                ),
                shape_group(
                    "Outer Dashed Track",
                    [
                        shape_ellipse((214, 214), name="Outer Orbit"),
                        shape_stroke(DEEP_SLATE, width=1.3, opacity=74, dashes=(5.5, 11.5, 0), name="Outer Dashes"),
                    ],
                    tr=transform_block(
                        for_group=True,
                        r=kf_continuous_rotation(op, 0, -360, segments=2, ease=EASE_ORBIT_GENTLE),
                    ),
                ),
            ],
        )
    )
    ind += 1

    # Layer 5: Architectural Horizon Micro-Ticks & Grounding Reflection Shadow
    layers.append(
        shape_layer(
            ind=ind,
            name="Sculpture Grounding Shadow & Ticks",
            op=op,
            pos=(cx, cy),
            shapes=[
                shape_group(
                    "Grounding Shadow",
                    [
                        shape_ellipse((36, 7), pos=(0, 44), name="Shadow Ellipse"),
                        shape_fill(DEEP_SLATE, opacity=100, name="Shadow Fill"),
                    ],
                    tr=transform_block(
                        for_group=True,
                        s=kf_scale([
                            (0, (82, 82), EASE_BREATHE),
                            (120, (112, 112), EASE_BREATHE),
                            (op, (82, 82), None),
                        ]),
                        o=kf_scalar([
                            (0, 15, EASE_BREATHE),
                            (120, 32, EASE_BREATHE),
                            (op, 15, None),
                        ]),
                    ),
                ),
                shape_group(
                    "Left Horizon Tick",
                    [
                        shape_path_line((-122, 0), (-113, 0), name="Tick L"),
                        shape_stroke(DEEP_SLATE, width=1.0, opacity=38, name="Tick L Stroke"),
                    ],
                ),
                shape_group(
                    "Right Horizon Tick",
                    [
                        shape_path_line((113, 0), (122, 0), name="Tick R"),
                        shape_stroke(DEEP_SLATE, width=1.0, opacity=38, name="Tick R Stroke"),
                    ],
                ),
            ],
        )
    )
    ind += 1

    # Layer 6 (Bottom): Whisper Ambient Mist
    layers.append(
        shape_layer(
            ind=ind,
            name="Quiet Ambient Mist",
            op=op,
            pos=(cx, cy),
            shapes=[
                shape_group(
                    "Mist",
                    [
                        shape_ellipse((190, 190), name="Mist Circle"),
                        shape_gradient_fill(
                            color_stops=[(0.0, GLACIAL_CYAN), (0.5, KLEIN_COBALT), (1.0, KLEIN_COBALT)],
                            opacity_stops=[(0.0, 0.14), (0.5, 0.05), (1.0, 0.0)],
                            start_pt=(0, 0),
                            end_pt=(95, 0),
                            grad_type=2,
                            name="Mist Grad",
                        ),
                    ],
                )
            ],
        )
    )

    return make_composition("vela_empty_orbit", w, h, op, layers)


# =============================================================================
# 6. RIGOROUS STRUCTURAL & AESTHETIC SELF-VALIDATION
# =============================================================================

def validate_lottie_composition(comp: dict[str, Any], expected_w: int, expected_h: int, expected_op: int) -> None:
    """Assert strict Bodymovin v5.9.6 & boss aesthetic compliance before writing."""
    name = comp["nm"]
    assert comp["v"] == LOTTIE_VERSION, f"{name}: bad version"
    assert comp["fr"] == FPS, f"{name}: bad fps"
    assert comp["ip"] == 0 and comp["op"] == expected_op, f"{name}: bad ip/op"
    assert comp["w"] == expected_w and comp["h"] == expected_h, f"{name}: bad size"
    assert comp["ddd"] == 0, f"{name}: must be 2D"
    assert len(comp["layers"]) > 0, f"{name}: no layers"

    def walk(node: Any, path: str) -> None:
        if isinstance(node, dict):
            # Validate gradient stop integrity
            if node.get("ty") in ("gf", "gs"):
                g = node["g"]
                keys = list(g.keys())
                assert keys.index("p") < keys.index("k"), f"{path}: 'p' must precede 'k' in gradient"
                p_cnt = g["p"]
                arr = g["k"]["k"]
                assert len(arr) >= p_cnt * 4, f"{path}: gradient array too short"
                rem = len(arr) - p_cnt * 4
                assert rem % 2 == 0, f"{path}: malformed gradient opacity stops"

            # Validate animated keyframe arrays
            if node.get("a") == 1 and isinstance(node.get("k"), list):
                kfs = node["k"]
                assert len(kfs) >= 2, f"{path}: animated property needs >=2 keyframes"
                prev_t = -1e9
                for idx, kf in enumerate(kfs):
                    assert "t" in kf and "s" in kf, f"{path}[{idx}]: missing t or s"
                    assert "e" not in kf, f"{path}[{idx}]: forbidden legacy 'e' field"
                    t = kf["t"]
                    assert t > prev_t, f"{path}[{idx}]: non-increasing keyframe time {t} <= {prev_t}"
                    prev_t = t
                    if idx < len(kfs) - 1:
                        assert "o" in kf and "i" in kf, f"{path}[{idx}]: missing cubic bezier o/i"
                        ox, oy = kf["o"]["x"], kf["o"]["y"]
                        ix, iy = kf["i"]["x"], kf["i"]["y"]
                        assert isinstance(ox, list) and isinstance(oy, list), f"{path}[{idx}]: o must use arrays"
                        assert isinstance(ix, list) and isinstance(iy, list), f"{path}[{idx}]: i must use arrays"
                        assert len(ox) == len(oy) == len(ix) == len(iy), f"{path}[{idx}]: handle dim mismatch"
                        # Reject robotic linear easing
                        is_linear = (
                            abs(ox[0] - oy[0]) < 1e-4
                            and abs(ix[0] - iy[0]) < 1e-4
                            and (abs(ox[0]) < 1e-4 or abs(ox[0] - 0.3333) < 1e-4 or abs(ox[0] - ix[0]) < 1e-4)
                        )
                        assert not is_linear, f"{path}[{idx}]: forbidden linear easing detected!"
                    else:
                        assert "o" not in kf and "i" not in kf, f"{path}[{idx}]: final keyframe must not have o/i"

            for k, v in node.items():
                walk(v, f"{path}.{k}")
        elif isinstance(node, list):
            for idx, item in enumerate(node):
                walk(item, f"{path}[{idx}]")

    walk(comp, name)


# =============================================================================
# 7. MAIN ENTRYPOINT
# =============================================================================

ASSETS: list[tuple[str, int, int, int, Callable[[], dict[str, Any]]]] = [
    ("vela_orb_idle.json", 400, 400, 240, build_vela_orb_idle),
    ("vela_orb_listening.json", 400, 400, 120, build_vela_orb_listening),
    ("vela_orb_speaking.json", 400, 400, 120, build_vela_orb_speaking),
    ("vela_memory_pulse.json", 280, 280, 150, build_vela_memory_pulse),
    ("vela_streak_spark.json", 240, 240, 120, build_vela_streak_spark),
    ("vela_wave_ribbon.json", 320, 80, 90, build_vela_wave_ribbon),
    ("vela_empty_orbit.json", 280, 280, 240, build_vela_empty_orbit),
]


def main() -> None:
    project_root = Path(__file__).resolve().parent.parent
    out_dir = project_root / "assets" / "animations"
    out_dir.mkdir(parents=True, exist_ok=True)

    print(f"Generating {len(ASSETS)} Vela Lottie (v{LOTTIE_VERSION}, {FPS}fps) assets -> {out_dir}\n")
    for filename, exp_w, exp_h, exp_op, builder in ASSETS:
        comp = builder()
        validate_lottie_composition(comp, exp_w, exp_h, exp_op)
        target = out_dir / filename
        payload = json.dumps(comp, separators=(",", ":"), ensure_ascii=False)
        target.write_text(payload, encoding="utf-8")
        size_kb = target.stat().st_size / 1024.0
        duration_s = exp_op / float(FPS)
        print(
            f"  [OK] {filename:<26} | {exp_w}x{exp_h} | {exp_op:>3}f ({duration_s:.1f}s) "
            f"| {len(comp['layers']):>2} layers | {size_kb:5.1f} KB"
        )
    print("\nAll 7 Vela Lottie assets generated and validated cleanly.")


if __name__ == "__main__":
    main()
