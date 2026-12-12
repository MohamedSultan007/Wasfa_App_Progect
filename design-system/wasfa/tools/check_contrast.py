#!/usr/bin/env python3
"""Verify WCAG 2.x contrast ratios for the Wasfa color tokens.

Standard library only. Exit code is 1 if any required pair fails, so it can
be reused in CI later. Usage:  python3 check_contrast.py
"""
import sys

# ---- Tokens (keep in sync with design-system/wasfa/MASTER.md) -------------
THEMES = {
    "light": {
        "background": "#F7FAFC",
        "surface": "#FFFFFF",
        "text": "#0F172A",
        "textMuted": "#64748B",
        "primary": "#0D9488",
        "onPrimary": "#0F172A",
        "primaryContainer": "#E9F7F6",
        "onPrimaryContainer": "#134E4A",
        "accent": "#0EA5E9",
        "onAccent": "#0F172A",
        "danger": "#DC2626",
        "onDanger": "#FFFFFF",
        "dangerContainer": "#FEECEC",
        "onDangerContainer": "#991B1B",
        "warningContainer": "#FFF6E5",
        "onWarningContainer": "#854D0E",
        "borderStrong": "#64748B",
        "focusRing": "#0D9488",
        "takenContainer": "#E6F9F0",
        "takenText": "#059669",
        "upcomingContainer": "#EBF5FF",
        "upcomingText": "#0284C7",
        "reviewContainer": "#FEECEC",
        "reviewText": "#DC2626",
    },
    "dark": {
        "background": "#0B1220",
        "surface": "#131D2E",
        "text": "#F1F5F9",
        "textMuted": "#94A3B8",
        "primary": "#2DD4BF",
        "onPrimary": "#042F2E",
        "primaryContainer": "#16263A",
        "onPrimaryContainer": "#CCFBF1",
        "accent": "#38BDF8",
        "onAccent": "#082F49",
        "danger": "#F87171",
        "onDanger": "#450A0A",
        "dangerContainer": "#3B1C27",
        "onDangerContainer": "#FECACA",
        "warningContainer": "#3B2E18",
        "onWarningContainer": "#FDE68A",
        "borderStrong": "#64748B",
        "focusRing": "#2DD4BF",
        "takenContainer": "#12352F",
        "takenText": "#6EE7B7",
        "upcomingContainer": "#16263A",
        "upcomingText": "#7DD3FC",
        "reviewContainer": "#3B1C27",
        "reviewText": "#FCA5A5",
    },
    "highContrast": {
        "background": "#FFFFFF",
        "surface": "#FFFFFF",
        "text": "#000000",
        "textMuted": "#333333",
        "primary": "#00382E",
        "onPrimary": "#FFFFFF",
        "primaryContainer": "#D7EBE4",
        "onPrimaryContainer": "#00241D",
        "accent": "#FFC107",
        "onAccent": "#000000",
        "danger": "#8C0F0A",
        "onDanger": "#FFFFFF",
        "dangerContainer": "#FFE3E0",
        "onDangerContainer": "#5C0A06",
        "warningContainer": "#FFEFC2",
        "onWarningContainer": "#3A2800",
        "borderStrong": "#000000",
        "focusRing": "#000000",
        "takenContainer": "#E6F9F0",
        "takenText": "#059669",
        "upcomingContainer": "#EBF5FF",
        "upcomingText": "#0284C7",
        "reviewContainer": "#FEECEC",
        "reviewText": "#DC2626",
    },
}

# (foreground, background, minimum ratio, description)
# 7.0 = WCAG AAA body text (our target), 4.5 = AA text, 3.0 = non-text UI.
PAIRS = [
    ("text", "background", 7.0, "body text on page"),
    ("text", "surface", 7.0, "body text on cards"),
    ("textMuted", "background", 4.5, "secondary text on page"),
    ("textMuted", "surface", 4.5, "secondary text on cards"),
    ("onPrimary", "primary", 4.5, "primary button label"),
    ("primary", "background", 3.0, "primary icon/accent on page"),
    ("primary", "surface", 3.0, "primary icon/accent on cards"),
    ("onPrimaryContainer", "primaryContainer", 7.0, "text on primary container"),
    ("onAccent", "accent", 4.5, "accent button label"),
    ("onDanger", "danger", 4.5, "danger button label"),
    ("danger", "background", 4.5, "danger text on page"),
    ("danger", "surface", 4.5, "danger text on cards"),
    ("onDangerContainer", "dangerContainer", 7.0, "warning card text"),
    ("onWarningContainer", "warningContainer", 4.5, "caution card text"),
    # Non-text contrast (WCAG 1.4.11)
    ("borderStrong", "background", 3.0, "control border vs page"),
    ("borderStrong", "surface", 3.0, "control border vs card"),
    ("focusRing", "background", 3.0, "focus ring vs page"),
    ("focusRing", "surface", 3.0, "focus ring vs card"),
    ("takenText", "takenContainer", 3.0, "taken status foreground"),
    ("upcomingText", "upcomingContainer", 3.0, "upcoming status foreground"),
    ("reviewText", "reviewContainer", 3.0, "review status foreground"),
]

ANY_OF = []


def _lin(channel: int) -> float:
    c = channel / 255
    return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4


def luminance(hex_color: str) -> float:
    h = hex_color.lstrip("#")
    r, g, b = (int(h[i:i + 2], 16) for i in (0, 2, 4))
    return 0.2126 * _lin(r) + 0.7152 * _lin(g) + 0.0722 * _lin(b)


def ratio(fg: str, bg: str) -> float:
    l1, l2 = sorted((luminance(fg), luminance(bg)), reverse=True)
    return (l1 + 0.05) / (l2 + 0.05)


def main() -> int:
    failures = 0
    for theme, tokens in THEMES.items():
        print(f"\n== {theme} ==")
        for fg, bg, minimum, label in PAIRS:
            value = ratio(tokens[fg], tokens[bg])
            ok = value >= minimum
            failures += not ok
            mark = "PASS" if ok else "FAIL"
            print(
                f"{mark}  {value:5.2f}:1 (min {minimum:>3})  "
                f"{fg} {tokens[fg]} on {bg} {tokens[bg]}  - {label}"
            )
        for option_a, option_b, minimum, label in ANY_OF:
            va = ratio(tokens[option_a[0]], tokens[option_a[1]])
            vb = ratio(tokens[option_b[0]], tokens[option_b[1]])
            ok = max(va, vb) >= minimum
            failures += not ok
            mark = "PASS" if ok else "FAIL"
            print(
                f"{mark}  {max(va, vb):5.2f}:1 (min {minimum:>3})  "
                f"{option_a[0]}={va:.2f} | {option_b[0]}={vb:.2f}  - {label}"
            )
    print(f"\nTotal failures: {failures}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
