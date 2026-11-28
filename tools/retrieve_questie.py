"""Fetch the parts of QuestieDB we use (github.com/Questie/QuestieDB): who gives and takes each quest, and where they stand.

  retrieve_questie.py           the pinned commit (data/raw/questiedb/COMMIT); files already fetched are kept
  retrieve_questie.py latest    move the pin to the repository's newest commit and fetch again

Licence: GPLv3 by the Questie team's intent, with older unlicensed contributions (see LICENSE.md in the download). Delphi
adopted GPLv3 so that this data can be used (2026-11-27).
Each download is logged in data/manifest.jsonl with URL, time, size and SHA-256.

Downloads are data. The correction files are Lua source; tools/questie_dump.lua reads them inside a closed environment that
has no file, process or module access.
"""
import hashlib
import json
import pathlib
import sys
import urllib.error

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from retrieve import ROOT, get, log, now  # noqa: E402

RAW = ROOT / 'raw' / 'questiedb'
REPO = 'Questie/QuestieDB'
FIRST_PIN = '661d7ff8ad44b0c59875c2605c0dfad0440fdbd1'          # the commit the quest files were first read at (2026-11-26)
FILES = [
    'LICENSE.md', 'PROVENANCE.md', 'gpl-3.0.md', 'README.md',
    'docs/forever.md', 'docs/forever-data.md', 'docs/forever-coordinate-audit.md', 'docs/forever-spatial-validation.md', 'docs/forever-delta-base.md',
    'src/meta/questMeta.lua', 'src/meta/npcMeta.lua', 'src/meta/objectMeta.lua', 'src/meta/itemMeta.lua',
    'data/Forever/foreverItemDB.lua', 'src/corrections/Forever/legacy/classicItemFixes.lua', 'src/corrections/Forever/generated/foreverBaseItem.lua',
    'src/corrections/Forever/traces/foreverItemTraces.lua', 'src/corrections/Forever/foreverItemFixes.lua',
    'src/corrections/enum/zones.lua', 'src/corrections/enum/factions.lua', 'src/corrections/enum/constants.lua', 'src/corrections/enum/quests.lua',
    'src/corrections/enum/npcs.lua', 'src/corrections/enum/expansions.lua', 'src/corrections/manifest.lua',
    'data/Forever/foreverQuestDB.lua', 'data/Forever/foreverNpcDB.lua', 'data/Forever/foreverObjectDB.lua', 'data/Forever/conversion.json',
    'src/corrections/Forever/legacy/classicQuestFixes.lua', 'src/corrections/Forever/legacy/classicNPCFixes.lua', 'src/corrections/Forever/legacy/classicObjectFixes.lua',
    'src/corrections/Forever/generated/foreverBaseQuest.lua', 'src/corrections/Forever/generated/foreverBaseNpc.lua', 'src/corrections/Forever/generated/foreverBaseObject.lua',
    'src/corrections/Forever/traces/foreverQuestTraces.lua', 'src/corrections/Forever/traces/foreverNpcTraces.lua', 'src/corrections/Forever/traces/foreverObjectTraces.lua',
    'src/corrections/Forever/traces/foreverQuestRelationTraces.lua',
    'src/corrections/Forever/foreverQuestFixes.lua', 'src/corrections/Forever/foreverNPCFixes.lua', 'src/corrections/Forever/foreverObjectFixes.lua',
    'support/Forever/Zones/areaIdToUiMapId.lua', 'support/Forever/Zones/uiMapIdToAreaId.lua', 'support/Forever/Zones/subZoneToParentZone.lua',
    'support/Forever/Zones/dungeons.lua', 'support/Forever/Zones/instanceIdToAreaId.lua',
    'support/Forever/FactionTemplates/factionTemplateClassic.lua', 'support/Forever/QuestXP/xpDB-traces.lua',
    'support/Forever/DropTables/classicItemDrops.lua', 'support/Forever/DropTables/itemDropCorrections.lua',
]


def main(latest):
    RAW.mkdir(parents=True, exist_ok=True)
    pin = RAW / 'COMMIT'
    old = pin.read_text().strip() if pin.exists() else FIRST_PIN
    sha = json.loads(get(f'https://api.github.com/repos/{REPO}/commits?per_page=1', 60))[0]['sha'] if latest else old
    fetched = kept = 0
    for path in FILES:
        dest = RAW / path
        if dest.exists() and sha == old:
            kept += 1
            continue
        url = f'https://raw.githubusercontent.com/{REPO}/{sha}/{path}'
        try:
            data = get(url, 120)
        except urllib.error.HTTPError as e:
            print(f'  not fetched ({e.code}): {path}')
            continue
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
        log({'url': url, 'path': f'questiedb/{path}', 'at': now(), 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest()})
        fetched += 1
    pin.write_text(sha)
    size = sum(p.stat().st_size for p in RAW.rglob('*') if p.is_file())
    print(f'QuestieDB at commit {sha[:10]}: {fetched} files fetched, {kept} kept, {size / 1e6:.1f} MB in {RAW}')


if __name__ == '__main__':
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    main(sys.argv[1:] == ['latest'])
