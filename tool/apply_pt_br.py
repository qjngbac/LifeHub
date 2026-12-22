#!/usr/bin/env python3
"""Apply pt-BR tr() wrapping to LifeHub's main surfaces.

Run from the repository root of a LifeHub checkout (the fork), after
copying lib/l10n/app_localizations.dart into place:

    python3 tool/apply_pt_br.py

It only rewrites the files listed in TARGETS: Chinese string literals
that exist as keys in ptBrStrings become tr('<original>'), an import is
added, and `const` is dropped where it would now wrap a non-constant
tr() call. The Chinese source strings themselves are never changed, so
zh_CN keeps rendering exactly as before.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
TARGETS = [
    "lib/app/home_screen.dart",
    "lib/features/settings/presentation/my_page.dart",
    "lib/features/today/presentation/today_page.dart",
    "lib/features/data_hub/presentation/data_hub_page.dart",
    "lib/shared/ui/create_dialogs.dart",
    "lib/features/onboarding/presentation/onboarding_page.dart",
    "lib/features/calendar/presentation/calendar_page.dart",
]
IMPORT = "import 'package:lifehub/l10n/app_localizations.dart';"


def load_keys():
    text = (ROOT / "lib/l10n/app_localizations.dart").read_text()
    return set(re.findall(r"^  '((?:[^'\\]|\\.)*)':", text, re.M))


def wrap_literals(text, keys):
    count = 0

    def repl(match):
        nonlocal count
        quote, body = match.group(1), match.group(2)
        if body in keys and "${" not in body:
            count += 1
            return f"tr({quote}{body}{quote})"
        return match.group(0)

    text = re.sub(r"(['\"])((?:(?!\1)[^\\]|\\.)*)\1", repl, text)
    return text, count


def drop_const_wrapping_tr(text):
    """Remove `const ` when its parenthesised/bracketed span contains tr(."""
    out = []
    i = 0
    for match in re.finditer(r"\bconst\s+", text):
        start, end = match.span()
        # Find the first opening bracket after const.
        j = end
        while j < len(text) and not text[j] in "([{":
            if text[j] in ";\n" and "=>" not in text[end:j]:
                break
            j += 1
        if j >= len(text) or text[j] not in "([{":
            continue
        depth = 0
        k = j
        while k < len(text):
            if text[k] in "([{":
                depth += 1
            elif text[k] in ")]}":
                depth -= 1
                if depth == 0:
                    break
            k += 1
        if "tr(" in text[j:k]:
            out.append((start, end))
    for start, end in reversed(out):
        text = text[:start] + text[end:]
    return text


def main():
    keys = load_keys()
    if not keys:
        sys.exit("no ptBrStrings keys found; copy app_localizations.dart first")
    for rel in TARGETS:
        path = ROOT / rel
        text = path.read_text()
        if IMPORT not in text:
            lines = text.splitlines(keepends=True)
            last_import = max(
                i for i, line in enumerate(lines) if line.startswith("import ")
            )
            lines.insert(last_import + 1, IMPORT + "\n")
            text = "".join(lines)
        text, count = wrap_literals(text, keys)
        text = drop_const_wrapping_tr(text)
        path.write_text(text)
        print(f"{rel}: {count} strings wrapped")


if __name__ == "__main__":
    main()
