"""Build, check and install the Delphi addon.

  python -I tools/addon.py check      export the data, then compile, lint, unit-test and check every game call
  python -I tools/addon.py install    the same checks, then copy addon/Delphi into the game's AddOns folder

Nothing is installed unless every check passes. The checks:
  1. tools/export_addon.py            writes addon/Delphi/Data.lua from the catalogue
     tools/check_data.py              contracts on the catalogue and Data.lua (pick-up spots from start items)
     tools/locale.py check            every translation in data/locale against the keys the code uses
     version                          the version /delphi about prints is the .toc's
  2. luac5.1 -p                       every file listed in the .toc compiles under Lua 5.1, the game's Lua
  3. luacheck                         lint: undefined globals, unused variables, shadowing (addon/.luacheckrc)
  4. addon/tests/run.lua              unit tests against a stand-in for the game (addon/tests/stub.lua)
  5. tools/check_addon_api.py         every game call, event, template, font and texture exists in the Forever export
The Lua tools live in devtools/ (Lua 5.1.5 from LuaBinaries, luacheck 1.2.0 from lunarmodules).
"""
import pathlib
import shutil
import subprocess
import sys

BASE = pathlib.Path(__file__).resolve().parents[1]
ADDON = BASE / 'addon'
SRC = ADDON / 'Delphi'
LUA = BASE / 'devtools' / 'lua51' / 'lua5.1.exe'
LUAC = BASE / 'devtools' / 'lua51' / 'luac5.1.exe'
LUACHECK = BASE / 'devtools' / 'luacheck' / 'luacheck.exe'
def game_dir():
    """The Forever client's folder: tools/local.json ({"game": "..."}, kept out of git), or WOW_FOREVER_DIR, or the usual place."""
    import json
    import os
    local = pathlib.Path(__file__).resolve().parent / 'local.json'
    if local.exists():
        return pathlib.Path(json.loads(local.read_text(encoding='utf-8'))['game'])
    return pathlib.Path(os.environ.get('WOW_FOREVER_DIR') or r'C:\Program Files (x86)\World of Warcraft\_forever_')


GAME_ADDONS = game_dir() / 'Interface' / 'AddOns'


def toc_files():
    return [line.strip() for line in (SRC / 'Delphi.toc').read_text(encoding='utf-8').splitlines() if line.strip() and not line.startswith('##')]


def step(name, cmd, cwd):
    print(f'\n== {name}')
    done = subprocess.run([str(c) for c in cmd], cwd=cwd, capture_output=True, text=True, encoding='utf-8', errors='replace')
    out = (done.stdout + done.stderr).strip().splitlines()
    for line in out[-12:]:
        print('   ' + line)
    if done.returncode != 0:
        sys.exit(f'FAILED: {name}')


def version():
    """The version /delphi about prints is the .toc's."""
    import re
    toc = re.search(r'^## Version:\s*(\S+)', (SRC / 'Delphi.toc').read_text(encoding='utf-8'), re.M).group(1)
    core = re.search(r'^D\.VERSION = "([^"]+)"', (SRC / 'Core.lua').read_text(encoding='utf-8'), re.M)
    print(f'\n== version\n   .toc {toc}, Core.lua {core and core.group(1)}')
    if not core or core.group(1) != toc:
        sys.exit('FAILED: version (set D.VERSION in Core.lua to the .toc version)')


def check():
    for tool in (LUA, LUAC, LUACHECK):
        if not tool.exists():
            sys.exit(f'missing {tool}; see the README, "Working on the addon"')
    files = toc_files()
    missing = [f for f in files if f != 'Data.lua' and not (SRC / f).exists()]
    if missing:
        sys.exit(f'the .toc lists files that do not exist: {missing}')
    step('export data', [sys.executable, '-I', BASE / 'tools' / 'export_addon.py'], BASE)
    step('data contracts', [sys.executable, '-I', BASE / 'tools' / 'check_data.py'], BASE / 'tools')
    step('translations against the keys', [sys.executable, '-I', BASE / 'tools' / 'locale.py', 'check'], BASE)
    version()
    step('compile under Lua 5.1', [LUAC, '-p'] + [SRC / f for f in files], ADDON)
    step('lint', [LUACHECK, '.', '--no-color'], ADDON)
    step('unit tests', [LUA, 'tests/run.lua'], ADDON)
    # The addon in every language it has a file for, and in one that puts each of its own words in brackets.
    for lang in ['xxXX'] + [f[len('Locale-'):-len('.lua')] for f in files if f.startswith('Locale-')]:
        step(f'in another language: {lang}', [LUA, 'tests/locale_smoke.lua', lang], ADDON)
    step('game calls against the Forever export', [sys.executable, '-I', BASE / 'tools' / 'check_addon_api.py'], BASE)
    print('\nall checks passed')
    return files


def install(files):
    if not GAME_ADDONS.exists():
        sys.exit(f'no AddOns folder at {GAME_ADDONS}')
    dest = GAME_ADDONS / 'Delphi'
    dest.mkdir(exist_ok=True)
    wanted = set(files) | {'Delphi.toc', 'LICENSE.md', 'NOTICE.md'}       # GPLv3: the licence travels with the addon
    for name in sorted(wanted):
        shutil.copy2(SRC / name, dest / name)
    stale = [p.name for p in dest.iterdir() if p.name not in wanted]
    print(f'\ninstalled {len(wanted)} files to {dest}')
    if stale:
        print(f'left alone (not ours to remove): {stale}')
    print('A new addon is picked up when the game starts. After later changes, /reload in game is enough unless the .toc changed.')


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    what = sys.argv[1] if len(sys.argv) > 1 else 'check'
    if what not in ('check', 'install'):
        sys.exit(__doc__)
    listed = check()
    if what == 'install':
        install(listed)
