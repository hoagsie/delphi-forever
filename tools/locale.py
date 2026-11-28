"""Delphi's own words, and their translations.

  python -I tools/locale.py keys     list every piece of text the addon can show: data/locale/keys.json
  python -I tools/locale.py check    hold every translation in data/locale/<language>.json against the keys
  python -I tools/locale.py build    check, then write addon/Delphi/Locale-<language>.lua and list them in the .toc

The English text is the key (addon/Delphi/Locale.lua says how that works). Keys come from two places: every L["..."]
in the addon's code, read from the source, and the names and hints that come from the data file and are shown by the
picker, asked of the addon itself (UI.LocaleDataKeys) under the stand-in for the game that the tests use.

A translation file is plain JSON, {"English text": "translation", ...}, one per language, named for the game's code for
that language (deDE, frFR, ...). They are the source; the Lua files are generated from them and never edited by hand.

What "check" holds a translation to:
  * every key is translated, and nothing is translated that is not a key;
  * the same %s, %d and the like, the same number of times (a translation may reorder them as %1$s, %2$d);
  * the same colour codes (|cffrrggbb ... |r) and line breaks, and the same spaces at either end;
  * a slash command inside a sentence (/delphi welcome) is left as it is.
"""
import collections
import json
import pathlib
import re
import subprocess
import sys

BASE = pathlib.Path(__file__).resolve().parents[1]
ADDON = BASE / 'addon'
SRC = ADDON / 'Delphi'
LUA = BASE / 'devtools' / 'lua51' / 'lua5.1.exe'
OUT = BASE / 'data' / 'locale'
LANGUAGES = ['deDE', 'esES', 'esMX', 'frFR', 'itIT', 'koKR', 'ptBR', 'ruRU', 'zhCN', 'zhTW']       # the languages the game comes in, besides English

LITERAL = re.compile(r'\bL\[\s*"((?:[^"\\\n]|\\.)*)"\s*\]')
ESCAPES = {'n': '\n', 't': '\t', '"': '"', "'": "'", '\\': '\\'}
SPEC = re.compile(r'%(?:(\d+)\$)?([-+ #0]*\d*(?:\.\d+)?[sdfiqxXgc])|%%')
COLOUR = re.compile(r'\|c[0-9a-fA-F]{8}|\|r')
COMMAND = re.compile(r'/delphi(?: (?:odyssey|professions|options|welcome|check|about|clear|list)\b(?: (?:save|load|delete|reset|clear)\b)?)?')

DATA_KEYS_LUA = r'''
package.path = "tests/?.lua;" .. package.path
local Stub = require("stub")
Stub.install()
local D = Stub.load("Delphi")
local function hex(s) return (s:gsub(".", function(c) return ("%02x"):format(c:byte()) end)) end
local keys = D.UI and D.UI.LocaleDataKeys and D.UI.LocaleDataKeys() or {}
for _, key in ipairs(keys) do print(hex(key)) end
'''


def unescape(text):
    def one(m):
        c = m.group(1)
        return chr(int(c)) if c.isdigit() else ESCAPES.get(c, c)
    return re.sub(r'\\(\d{1,3}|.)', one, text)


def strip_dev(text):
    out, skipping = [], False
    for line in text.replace('\r\n', '\n').split('\n'):
        mark = line.strip()
        if mark == '--@do-not-package@':
            skipping = True
        elif mark == '--@end-do-not-package@':
            skipping = False
        elif not skipping:
            out.append(line)
    return '\n'.join(out)


def toc_files():
    return [l.strip() for l in (SRC / 'Delphi.toc').read_text(encoding='utf-8').splitlines() if l.strip() and not l.startswith('#')]


def keys():
    """{key: [where it is used]}"""
    found = collections.defaultdict(list)
    for name in toc_files():
        if name in ('Data.lua', 'Locale.lua') or name.startswith('Locale-'):
            continue
        for m in LITERAL.finditer(strip_dev((SRC / name).read_text(encoding='utf-8'))):
            key = unescape(m.group(1))
            if name not in found[key]:
                found[key].append(name)
    done = subprocess.run([str(LUA), '-e', DATA_KEYS_LUA], cwd=ADDON, capture_output=True, text=True, encoding='utf-8', errors='replace')
    if done.returncode:
        sys.exit('could not ask the addon for its data labels:\n' + done.stdout[-800:] + done.stderr[-1500:])
    for line in done.stdout.split():
        key = bytes.fromhex(line).decode('utf-8')
        if 'the data' not in found[key]:
            found[key].append('the data')
    return dict(sorted(found.items()))


def specs(text):
    return sorted(m.group(2) for m in SPEC.finditer(text) if m.group(2))


def specs_in_order(text):
    return [m.group(2) for m in SPEC.finditer(text) if m.group(2)]


def problems(key, value):
    out = []
    if not isinstance(value, str) or not value.strip():
        return ['empty']
    if specs(key) != specs(value):
        out.append(f'patterns differ: {specs(key)} against {specs(value)}')
    numbered = [m.group(1) for m in SPEC.finditer(value) if m.group(2)]
    if any(numbered) and not all(numbered):
        out.append('some patterns are numbered (%1$s) and some are not: number all or none')
    elif not any(numbered) and [s[-1] for s in specs_in_order(key)] != [s[-1] for s in specs_in_order(value)]:
        out.append('the patterns come in another order: number them (%1$s, %2$d) to say which value each takes')
    elif numbered and all(numbered):
        # A numbered pattern names which value it takes; that value's kind is fixed by the English.
        in_order = [m.group(2) for m in SPEC.finditer(key) if m.group(2)]
        for m in SPEC.finditer(value):
            if m.group(2):
                n = int(m.group(1))
                if not 1 <= n <= len(in_order):
                    out.append(f'%{n}$ names a value that is not there')
                elif in_order[n - 1][-1] != m.group(2)[-1]:
                    out.append(f'%{n}${m.group(2)} takes value {n}, which is a %{in_order[n - 1]}')
    if sorted(COLOUR.findall(key.lower())) != sorted(COLOUR.findall(value.lower())):
        out.append('colour codes differ')
    if key.count('\n') != value.count('\n'):
        out.append('line breaks differ')
    if (key[:1] == ' ') != (value[:1] == ' ') or (key[-1:] == ' ') != (value[-1:] == ' '):
        out.append('a space at one end was gained or lost')
    if sorted(COMMAND.findall(key)) != sorted(COMMAND.findall(value)):
        out.append('a slash command was changed')
    if '|' in value.replace('|c', '').replace('|r', '').replace('||', '') and '|' not in key.replace('|c', '').replace('|r', '').replace('||', ''):
        out.append('a "|" that the game would read as a code')
    return out


def check(wanted):
    ok, report = True, {}
    for lang in LANGUAGES:
        path = OUT / f'{lang}.json'
        if not path.exists():
            print(f'{lang}: no translation')
            continue
        words = json.loads(path.read_text(encoding='utf-8'))
        missing = [k for k in wanted if k not in words]
        extra = [k for k in words if k not in wanted]
        bad = {k: p for k in wanted if k in words for p in [problems(k, words[k])] if p}
        same = sum(1 for k in wanted if words.get(k) == k)
        report[lang] = words
        line = f'{lang}: {len(wanted) - len(missing)} of {len(wanted)} translated'
        if missing or extra or bad:
            ok = False
            line += f' | missing {len(missing)} | not a key {len(extra)} | faulty {len(bad)}'
        print(line + (f' | same as the English: {same}' if same else ''))
        for k in missing[:5]:
            print(f'    missing: {k[:90]!r}')
        for k in extra[:5]:
            print(f'    not a key: {k[:90]!r}')
        for k, p in list(bad.items())[:8]:
            print(f'    faulty: {k[:70]!r}: {"; ".join(p)}')
    return ok, report


def lua_string(text):
    return '"' + text.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n').replace('\r', '') + '"'


def build(wanted, report):
    made = []
    for lang, words in report.items():
        lines = [f'-- Delphi in {lang}. Generated by tools/locale.py from data/locale/{lang}.json: change that file, not this one.',
                 '-- The translations were made by a language model and have not been checked by a native speaker.',
                 'local _, D = ...', f'D.AddLocale("{lang}", {{']
        lines += [f'    [{lua_string(k)}] = {lua_string(words[k])},' for k in wanted if k in words and words[k] != k]
        lines += ['})', '']
        (SRC / f'Locale-{lang}.lua').write_text('\n'.join(lines), encoding='utf-8', newline='\n')
        made.append(f'Locale-{lang}.lua')
    toc = SRC / 'Delphi.toc'
    text = toc.read_text(encoding='utf-8')
    nl = '\r\n' if '\r\n' in text else '\n'
    kept = [l for l in text.split(nl) if not re.fullmatch(r'Locale-\w+\.lua', l.strip())]
    at = kept.index('Locale.lua') + 1
    toc.write_text(nl.join(kept[:at] + made + kept[at:]), encoding='utf-8', newline='')
    for stale in SRC.glob('Locale-*.lua'):
        if stale.name not in made:
            stale.unlink()
    print(f'wrote {len(made)} language files and listed them in the .toc')


def main():
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    what = sys.argv[1] if len(sys.argv) > 1 else 'keys'
    if what not in ('keys', 'check', 'build'):
        sys.exit(__doc__)
    wanted = keys()
    OUT.mkdir(parents=True, exist_ok=True)
    if what == 'keys':
        (OUT / 'keys.json').write_text(json.dumps(wanted, ensure_ascii=False, indent=1) + '\n', encoding='utf-8', newline='\n')
    by_place = collections.Counter(p for places in wanted.values() for p in places)
    print(f'{len(wanted)} keys | ' + ', '.join(f'{p} {n}' for p, n in sorted(by_place.items())))
    if what == 'keys':
        return
    ok, report = check(wanted)
    if what == 'build':
        if not ok:
            sys.exit('NOT built: see above')
        build(wanted, report)
    sys.exit(0 if ok else 1)


if __name__ == '__main__':
    main()
