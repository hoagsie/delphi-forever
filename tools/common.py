"""Shared paths, vocabularies and helpers.

The build has two inputs and nothing else:
  data/raw/eg-link/     Efficient Games open data (CC BY 4.0), as downloaded
  data/annotations/     what we added: quest readings, chain readings, link verdicts
"""
import collections
import hashlib
import json
import pathlib
import re

BASE = pathlib.Path(__file__).resolve().parents[1]
DATA = BASE / 'data'
EG_RAW = DATA / 'raw' / 'eg-link'
EG = DATA / 'eg'                    # built from EG_RAW by build_eg.py
ANN = DATA / 'annotations'          # ours; the only hand- or reader-made data
CHAINS = DATA / 'chains-clean'      # built by rebuild_chains.py
FINAL = DATA / 'final'              # built by finalize.py
WORK = BASE / 'work'                # packets and raw reader output for a pass in progress

CREDIT = 'Data from Efficient Games (https://efficient.games), licensed under CC BY 4.0.'

FEEL = ['dread', 'menace', 'sorrow', 'warmth', 'romance', 'whimsy', 'comedy', 'wonder', 'intrigue', 'tension', 'heroism', 'triumph', 'moral_unease', 'grotesque']
MOODS = ['spooky', 'sad', 'heartwarming', 'funny', 'dark_comedy', 'mystery', 'heroic', 'trial', 'romantic', 'twist', 'villainous']
SUBJECTS = ['undead', 'demons', 'cults', 'dragons', 'magic', 'nature', 'spirits', 'beasts', 'war', 'spies', 'outlaws', 'sea', 'gadgets', 'ruins',
            'home', 'faith', 'tribes', 'craft', 'festival', 'training', 'revenge', 'rescue']
QUEST_KEYS = {'kind', 'id', 'name', 'text_sufficiency', 'narrative_weight', 'synopsis', 'player_actions', 'presentation', 'events', 'feel', 'moods',
              'dissonance', 'themes', 'arc_role', 'pitch', 'evidence', 'confidence', 'review'}
CHAIN_KEYS = {'kind', 'chain_id', 'quest_ids', 'title', 'arc', 'arc_shape', 'coherence', 'payoff', 'feel', 'moods', 'dissonance', 'themes', 'pitch',
              'best_for', 'confidence', 'review'}
ENUMS = {'text_sufficiency': {'rich', 'adequate', 'thin', 'none'}, 'narrative_weight': {'story', 'story_errand', 'flavored_work', 'plain_work'},
         'confidence': {'low', 'medium', 'high'}}
DISSONANCE = {'none', 'cheerful_over_grim', 'grim_over_kind', 'noble_over_dirty', 'deadpan_over_absurd', 'sincere_but_unreliable'}

# The second layer of tags (docs/FACETS.md): fixed values per facet. 'other' carries a name the list lacks.
FACETS = {
    'people': ['trolls', 'ogres', 'centaur', 'quilboar', 'furbolgs', 'gnolls', 'kobolds', 'harpies', 'troggs', 'murlocs', 'naga', 'satyrs', 'grimtotem', 'dark_iron',
               'blackrock_orcs', 'dragonmaw', 'dragonkin', 'worgen', 'goblins', 'highborne', 'silithid', 'wildkin', 'tauren', 'skyborne', 'draenei', 'giants', 'other'],
    'place': ['landmark'],
    'conflict': ['magram_gelkis', 'hillsbrad', 'darrowshire', 'scourge_war', 'arathi', 'redridge', 'wetlands_dark_iron', 'dragonmaw_war', 'kolkar', 'galak', 'westfall', 'ashenvale',
                 'alterac', 'ahnqiraj', 'silithus', 'dustwallow', 'scarlet_war', 'trogg_war', 'silverpine', 'stranglethorn', 'blackrock_mountain', 'hyjal', 'high_order',
                 'al_aketh_war', 'riverglades', 'nightmare', 'other'],
    'order': ['church_of_light', 'elune', 'cenarion_circle', 'earthen_ring', 'argent_dawn', 'scarlet_crusade', 'cult_of_the_damned', 'shadow_council', 'twilights_hammer', 'hakkar',
              'dark_strand', 'al_aketh', 'high_order', 'kirin_tor', 'royal_apothecary_society', 'defias', 'syndicate', 'venture_co', 'si7', 'explorers_league', 'zandalar',
              'timbermaw', 'steamwheedle', 'bloodsail', 'blackwater_raiders', 'thorium_brotherhood', 'bandarion_keep', 'shattered_hand', 'ravenholdt', 'deathstalkers',
              'mithril_order', 'blackthorne_pact', 'ashen_reign', 'other'],
    'craft': ['cooking', 'engineering', 'blacksmithing', 'alchemy', 'leatherworking', 'tailoring', 'jewelcrafting', 'mining', 'herbalism', 'fishing', 'enchanting', 'first_aid',
              'skinning', 'delivery', 'trade', 'war_effort', 'camping', 'other'],
    'power': ['arcane', 'fel', 'necromancy', 'light', 'elune', 'nature', 'elements', 'ancestors', 'voodoo', 'old_gods', 'titan', 'wild_gods', 'shadow', 'time', 'other'],
}

# Values added to the lists after the first tagging pass, with the names readers had given them under 'other'.
# promote_tags() reads an earlier 'other' tag as the value it now has; the annotation keeps what the reader wrote.
OTHER_TO_VALUE = {
    'people': {'draenei': 'draenei', 'lost ones': 'draenei', 'dragonmaw': 'dragonmaw', 'giants': 'giants'},
    'conflict': {"al'aketh cult war": 'al_aketh_war', 'riverglades': 'riverglades', 'dragonmaw war': 'dragonmaw_war', 'galak centaur raids': 'galak'},
    'order': {'order of bandarion keep': 'bandarion_keep', 'shattered hand': 'shattered_hand', 'ravenholdt': 'ravenholdt', 'deathstalkers': 'deathstalkers',
              'mithril order': 'mithril_order', 'blackthorne pact': 'blackthorne_pact', 'ashen reign': 'ashen_reign', 'blackwater raiders': 'blackwater_raiders'},
    'craft': {'jewelcrafting': 'jewelcrafting'},
    'power': {'shadow': 'shadow', 'curse': 'shadow', 'time': 'time'},
}

# Names readers gave under 'other' that mean the same thing. Used when counting; the annotations keep what the reader wrote.
OTHER_ALIASES = {
    'forsaken paladin order of bandarion keep': 'order of bandarion keep', 'riverglades twilight war': 'riverglades', 'farholde campaign': 'riverglades',
    'dragonmaw orcs': 'dragonmaw', 'dragonmaw foothold in the wetlands': 'dragonmaw war', 'ravenholdt assassins': 'ravenholdt', 'sea giants': 'giants',
    'twilight shadow magic': 'shadow', 'animal_spirit_shamanism': 'animal spirits', "earthmother's sun god an'she": "an'she",
    'galak centaur vs freewind post': 'galak centaur raids', 'galak centaur vs thousand needles tauren': 'galak centaur raids', 'galak centaur raid on mulgore': 'galak centaur raids',
}

def promote_tags(tags):
    """A copy of one line's facet tags in which an 'other' tag whose name has since joined the lists carries that value."""
    out = {}
    for facet, ts in (tags or {}).items():
        out[facet] = []
        for t in ts:
            if t['v'] == 'other':
                name = (t.get('name') or '').strip().lower()
                name = OTHER_ALIASES.get(name, name)
                value = OTHER_TO_VALUE.get(facet, {}).get(name)
                if value:
                    t = {**t, 'v': value}
            out[facet].append(t)
    return out


# Placeholder and leftover quests the server still describes.
# Titles that mark a quest as a developer's leftover. Only the markers themselves: plain words such as "old" and "test" were
# here once and threw out real quests ("Test of Faith", "Poor Old Blanchy", "The Old Ways"), found when the game reported
# quests a player had done that the catalogue lacked (2026-11-27).
JUNK = re.compile(r'unused|\bnyi\b|zzold|deprecated|\breuse\b|<txt>|<test>|\[ph\]|\btest (kill )?quest\d*\b', re.I)

# Race bits (the game's PlayableRaceBit values) grouped by side. Bits 32 and 33 are Forever's two Skyborne races.
ALLIANCE = 0x55155555b1354c4d
HORDE = 0xaa2aaaaa4e0ab3b2


# The playable races and their mask bits. Both Skyborne races are called "Skyborne" in game; the side tells them apart.
RACE_BITS = {0: 'Human', 1: 'Orc', 2: 'Dwarf', 3: 'Night Elf', 4: 'Undead', 5: 'Tauren', 6: 'Gnome', 7: 'Troll', 32: 'Skyborne (Alliance)', 33: 'Skyborne (Horde)'}
SIDE_RACES = {'Alliance': {'Human', 'Dwarf', 'Night Elf', 'Gnome', 'Skyborne (Alliance)'}, 'Horde': {'Orc', 'Undead', 'Tauren', 'Troll', 'Skyborne (Horde)'}}
ALL_RACES = 0xffffffffffffffff


def races_of(mask):
    """(scope, races) for a race mask. scope: 'all' every race, 'side' one whole side, 'races' a narrower set (listed), 'unknown' no mask."""
    if not mask:
        return 'unknown', None
    if mask == ALL_RACES:
        return 'all', None
    names = [n for b, n in RACE_BITS.items() if mask >> b & 1]
    if set(names) in SIDE_RACES.values():
        return 'side', None
    return ('races', names) if names else ('unknown', None)


def ver(name):
    return [int(x) for x in name.split('.')]


def norm(s):
    return re.sub(r'[^a-z0-9]+', ' ', (s or '').lower()).strip()


def side_of(mask):
    if not mask:
        return 'Both'
    a, h = mask & ALLIANCE, mask & HORDE
    return 'Both' if a and h else 'Alliance' if a else 'Horde' if h else 'Both'


def render(text):
    """Game placeholders become readable stand-ins."""
    if not text:
        return ''
    text = text.replace('\r\n', '\n')
    text = re.sub(r'\$[Gg]\s*([^:;]*):([^;]*);', r'\1/\2', text)
    text = re.sub(r'\$[Bb]', '\n', text)
    text = re.sub(r'\$[Nn]', '<name>', text)
    text = re.sub(r'\$[Cc]', '<class>', text)
    text = re.sub(r'\$[Rr]', '<race>', text)
    text = re.sub(r'[ \t]+', ' ', text)
    return re.sub(r'\n\s*\n+', '\n', text).strip()


def text_sig(offer, objective):
    """Fingerprint of the text a reading rests on. A different value later means the text changed or appeared."""
    body = norm(render(offer)) + '|' + norm(render(objective))
    return hashlib.sha1(body.encode('utf-8')).hexdigest()[:12] if body != '|' else None


def load_jsonl(path):
    path = pathlib.Path(path)
    if not path.exists():
        return []
    return [json.loads(l) for l in path.read_text(encoding='utf-8').splitlines() if l.strip()]


def dump_jsonl(path, rows):
    path = pathlib.Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(''.join(json.dumps(r, ensure_ascii=False) + '\n' for r in rows), encoding='utf-8')


def check(o):
    """Schema problems in one reader line."""
    probs = []
    need = QUEST_KEYS if o.get('kind') == 'quest' else CHAIN_KEYS
    if need - o.keys():
        probs.append(f'missing {sorted(need - o.keys())}')
    for k, allowed in ENUMS.items():
        if k in o and o[k] not in allowed:
            probs.append(f'{k}={o[k]!r}')
    if (o.get('dissonance') or {}).get('type') not in DISSONANCE:
        probs.append(f"dissonance={(o.get('dissonance') or {}).get('type')!r}")
    bad = [k for k in FEEL if not isinstance((o.get('feel') or {}).get(k), int) or not 0 <= o['feel'][k] <= 3]
    if bad:
        probs.append(f'feel bad {bad}')
    if set(o.get('moods') or []) - set(MOODS):
        probs.append(f"moods {sorted(set(o['moods']) - set(MOODS))}")
    return probs


def read_reader_file(path, problems):
    """Lines a reader wrote: one JSON object per line, kind quest or chain."""
    out = []
    for n, line in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
        line = line.strip()
        if not line or line.startswith('```'):
            continue
        try:
            o = json.loads(line)
        except json.JSONDecodeError as e:
            problems.append(f'{path.name}:{n} bad JSON ({e.msg})')
            continue
        if o.get('kind') not in ('quest', 'chain'):
            problems.append(f'{path.name}:{n} unknown kind')
            continue
        for p in check(o):
            problems.append(f"{path.name}:{n} {o.get('id') if o['kind'] == 'quest' else o.get('chain_id')} {p}")
        out.append(o)
    return out


def profile(own, steps_in_order):
    """Which descriptors belong to a chain and which are one-offs.

    own        the chain as a whole carries it
    recurrent  two or more steps carry it
    opening    only the first step carries it (the hook)
    ending     only the last step carries it (the payoff)
    passing    one step somewhere in the middle carries it
    """
    count = collections.Counter(d for s in steps_in_order for d in dict.fromkeys(s))    # first-seen order, so output is stable
    out = {d: 'own' for d in own}
    for d, n in count.items():
        if d in out:
            continue
        out[d] = 'recurrent' if n >= 2 else 'opening' if d in steps_in_order[0] else 'ending' if d in steps_in_order[-1] else 'passing'
    return out, {d: count.get(d, 0) for d in out}
