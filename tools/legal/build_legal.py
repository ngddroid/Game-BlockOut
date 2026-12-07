#!/usr/bin/env python3
"""Build the self-contained Cubie Gates legal pages.

Reads the templates in tools/legal/src/ and writes single-file HTML pages, with inline CSS,
inline JS and both game fonts embedded as base64 @font-face rules, to:

    game/assets/legal/terms.html
    game/assets/legal/privacy.html

Edit the text in src/pages/*.html, the shared look in src/styles.css and src/layout.html, and
the names, email, country and dates in src/vars.json, then run:

    python3 tools/legal/build_legal.py

Placeholders such as [CONTACT EMAIL] that are still unfilled are highlighted in the output so
they are easy to spot. The pages make no network requests (checked at build time).
No third-party Python packages are needed (Python 3.8+).
"""

import base64
import html
import json
import re
import sys
from pathlib import Path

TOOLS_DIR = Path(__file__).resolve().parent
SRC_DIR = TOOLS_DIR / "src"
REPO_ROOT = TOOLS_DIR.parent.parent
GAME_DIR = REPO_ROOT / "game"
FONT_DIR = GAME_DIR / "assets" / "fonts"
OUT_DIR = GAME_DIR / "assets" / "legal"

# (CSS family, file, extra @font-face descriptors)
FONTS = [
    ("Lilita One", "LilitaOne-Regular.ttf", "font-weight: 400; font-style: normal;"),
    # Variable font: weight 300-700, width 75%-125%.
    ("Fredoka", "Fredoka.ttf", "font-weight: 300 700; font-stretch: 75% 125%; font-style: normal;"),
]

ICON_CHECK = (
    '<svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">'
    '<path d="M5 12.5l4.3 4.3L19 7.2" fill="none" stroke="currentColor" stroke-width="3.4" '
    'stroke-linecap="round" stroke-linejoin="round"/></svg>'
)

TOKEN_RE = re.compile(r"\{\{([A-Z0-9_]+)\}\}")
FRONT_MATTER_RE = re.compile(r"^\s*<!--(.*?)-->", re.S)
PLACEHOLDER_RE = re.compile(r"\[(?:[A-Z][A-Z0-9]*)(?: [A-Z0-9]+)*\]")
TAG_SPLIT_RE = re.compile(r"(<[^>]+>)")


def read_text(path):
    return path.read_text(encoding="utf-8")


def font_faces():
    rules = []
    for family, filename, descriptors in FONTS:
        path = FONT_DIR / filename
        if not path.is_file():
            sys.exit("Font not found: %s" % path)
        data = base64.b64encode(path.read_bytes()).decode("ascii")
        rules.append(
            '@font-face {\n'
            '  font-family: "%s";\n'
            '  src: url(data:font/ttf;base64,%s) format("truetype");\n'
            '  %s\n'
            '  font-display: block;\n'
            '}' % (family, data, descriptors)
        )
    return "\n".join(rules)


def parse_page(path):
    """Returns (meta dict, body) for a page template with a leading <!-- key: value --> block."""
    text = read_text(path)
    meta = {}
    match = FRONT_MATTER_RE.match(text)
    if match:
        for line in match.group(1).splitlines():
            key, sep, value = line.partition(":")
            if sep and key.strip() and " " not in key.strip():
                meta[key.strip().lower()] = value.strip()
        text = text[match.end():]
    if "title" not in meta or "output" not in meta:
        sys.exit("%s: the leading comment needs 'title:' and 'output:' lines" % path)
    return meta, text.strip("\n")


def fill(template, values, where):
    def replace(match):
        key = match.group(1)
        if key not in values:
            sys.exit("%s: unknown token {{%s}}" % (where, key))
        return values[key]

    # Two passes so values may contain tokens too (e.g. a title containing {{GAME_NAME}}).
    return TOKEN_RE.sub(replace, TOKEN_RE.sub(replace, template))


def highlight_placeholders(markup):
    """Wraps unfilled [PLACEHOLDERS] in text nodes (not inside tags/attributes) with <mark>."""
    parts = TAG_SPLIT_RE.split(markup)
    in_raw = False
    for i, part in enumerate(parts):
        if part.startswith("<"):
            lowered = part.lower()
            if lowered.startswith(("<script", "<style", "<title")):
                in_raw = True
            elif lowered.startswith(("</script", "</style", "</title")):
                in_raw = False
            continue
        if not in_raw:
            parts[i] = PLACEHOLDER_RE.sub(lambda m: '<mark class="ph">%s</mark>' % m.group(0), part)
    return "".join(parts)


def check_offline(markup, where):
    """Fails the build if the page would load anything from the network."""
    problems = []
    for match in re.finditer(r"url\(\s*['\"]?(?!data:)([^'\")\s]+)", markup):
        problems.append("CSS url(%s)" % match.group(1))
    for match in re.finditer(r"<(?:script|img|link|iframe|source|video|audio|embed|object)\b[^>]*"
                             r"\b(?:src|href|data)\s*=\s*['\"](?!data:|#)([^'\"]+)", markup, re.I):
        problems.append("resource %s" % match.group(1))
    if re.search(r"@import\b", markup):
        problems.append("@import")
    if problems:
        sys.exit("%s would make network requests: %s" % (where, ", ".join(problems)))


def contact_email_link(email):
    if "@" in email and not email.startswith("["):
        safe = html.escape(email, quote=True)
        return '<a href="mailto:%s">%s</a>' % (safe, safe)
    return html.escape(email)


def main():
    values = json.loads(read_text(SRC_DIR / "vars.json"))
    values = {key: str(value) for key, value in values.items()}
    values["CONTACT_EMAIL_LINK"] = contact_email_link(values.get("CONTACT_EMAIL", ""))
    values["ICON_CHECK"] = ICON_CHECK
    values["GENERATED_NOTICE"] = (
        "Generated by tools/legal/build_legal.py from tools/legal/src/. "
        "Edit the templates there and rebuild instead of editing this file."
    )

    layout = read_text(SRC_DIR / "layout.html")
    shared = {
        "FONT_FACES": font_faces(),
        "STYLES": read_text(SRC_DIR / "styles.css").strip(),
        "SCRIPT": read_text(SRC_DIR / "app.js").strip(),
    }

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    pages = sorted((SRC_DIR / "pages").glob("*.html"))
    if not pages:
        sys.exit("No page templates in %s" % (SRC_DIR / "pages"))

    for page_path in pages:
        meta, body = parse_page(page_path)
        page_values = dict(values)
        page_values["PAGE_TITLE"] = meta["title"]
        page_values["CONTENT"] = fill(body, values, page_path.name)

        # Fill everything except the large shared blocks, then highlight placeholders, then
        # insert CSS/JS/fonts (so their contents are never scanned or rewritten).
        markup = fill(layout, dict(page_values, **{k: "{{%s}}" % k for k in shared}), "layout.html")
        markup = highlight_placeholders(markup)
        unfilled = sorted(set(re.findall(r'<mark class="ph">(.*?)</mark>', markup)))
        markup = TOKEN_RE.sub(lambda m: shared[m.group(1)], markup)

        where = meta["output"]
        check_offline(markup, where)
        out_path = OUT_DIR / meta["output"]
        with open(out_path, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(markup)

        print("Wrote %s (%.0f KB)%s" % (
            out_path.relative_to(REPO_ROOT),
            out_path.stat().st_size / 1024.0,
            ("  unfilled: " + ", ".join(unfilled)) if unfilled else "",
        ))


if __name__ == "__main__":
    main()
