"""Tag the quests that form the minimum bar of a character's journey, whatever stories the player picks.

Worked out from Efficient Games facts only: the quest's category, title and own text, and the rebuilt chains.

Kinds:
  class       a class's own quests. tier 'core' (levelling) or 'endgame' (raid hand-ins, level-60 gear)
  mount       riding skill and first-mount quests, class mounts. tier 'basic' or 'epic'
  profession  a profession's quests and its camping lesson. Opt-in per profession.
  feature     switches on a game system (so far: camping)
  access      attunements and keys for dungeons and raids. Only matters if the player opts into that content.

Efficient Games has no class mask, so a class-only quest filed under a zone was invisible until QuestieDB was joined in
(heal.py puts its class limit in `classes`). A quest limited to one class is that class's quest, whatever its category.
Still unseen: a quest that quietly needs a profession skill is tagged only when a chain or its wording gives it away.
"""
import collections
import re

from common import JUNK

# The game's quest category ids (QuestSort). 666 is Forever's Camping category.
CLASS_SORT = {61: 'Warlock', 81: 'Warrior', 82: 'Shaman', 141: 'Paladin', 161: 'Mage', 162: 'Rogue', 261: 'Hunter', 262: 'Priest', 263: 'Druid'}
PROF_SORT = {24: 'Herbalism', 101: 'Fishing', 121: 'Blacksmithing', 181: 'Alchemy', 182: 'Leatherworking', 201: 'Engineering', 264: 'Tailoring', 304: 'Cooking',
             324: 'First Aid'}
CAMPING_SORT = 666
RAID_INFO = 62
MOUNT_NAME = re.compile(r"^Learning to Ride$|^Your First |^A Steed in Death|^Swift as the Wind$|^An Epic Ride|^A Paladin's Steed$|Felsteed|Dreadsteed", re.I)
MOUNT_TEXT = re.compile(r'\b(charger|warhorse|felsteed|dreadsteed|riding skill|choose your first mount)\b', re.I)
RIDING_TEXT = re.compile(r'riding skill|choose your first mount', re.I)
SPECIALISATION = re.compile(r'^(Gnomish|Goblin|Gnome) Engineering$|(Dragonscale|Elemental|Tribal) Leatherworking|^The (Way|Art) of the (Weaponsmith|Armorsmith)|'
                            r'^The Origins of Smithing$|^(Swordsmith|Hammersmith|Axesmith)', re.I)
ACCESS = re.compile(r'attune|seal of ascension|skeleton key|drakefire amulet|key to (the )?(scholomance|city|searing gorge)|scepter of the shifting sands', re.I)


def tag_all(quests, texts, chains):
    """quests: id -> facts row; texts: id -> text row; chains: list with quest_ids. Returns id -> {kind: detail}."""
    tagged = collections.defaultdict(dict)
    cls = {}
    for i, q in quests.items():
        if q.get('category_id') in CLASS_SORT and not JUNK.search(q.get('title') or ''):
            cls[i] = (CLASS_SORT[q['category_id']], 'class category')
    # A quest QuestieDB limits to one class is that class's quest, wherever the game files it.
    for i, q in quests.items():
        only = q.get('classes') or []
        if i not in cls and len(only) == 1 and not JUNK.search(q.get('title') or ''):
            cls[i] = (only[0], 'questie class limit')
    # A quest with no category is a class's too when it sits in a chain that is mostly that class's quests
    # ("The Hunter's Path" leading into "Taming the Beast"). A zone chain that merely ends in one class quest is left alone.
    for c in chains:
        ids = [i for i in c['quest_ids'] if i in quests]
        named = collections.Counter(cls[i][0] for i in ids if i in cls)
        other = [i for i in ids if i not in cls and quests[i].get('category_id')]
        if len(named) == 1 and not other and sum(named.values()) * 3 >= len(ids) * 2:
            for i in ids:
                cls.setdefault(i, (next(iter(named)), 'in a class quest chain'))

    for i, q in quests.items():
        name = q.get('title') or ''
        if not name or JUNK.search(name):
            continue
        t = texts.get(i, {})
        blob = ' '.join((name, t.get('objective') or '', t.get('offer') or ''))
        level, min_level = q.get('level') or 0, q.get('min_level') or 0
        rewards = q.get('rewards') or {}
        teaches = [s for s in [rewards.get('spellId')] + [d.get('spellId') for d in rewards.get('displaySpells') or []] if s]
        if i in cls:
            endgame = q.get('quest_info_id') == RAID_INFO or (min_level >= 58 and not teaches) or bool(q.get('repeatable'))
            # Found by its class limit alone, a level-58+ or dungeon quest is a gear hand-in, not part of levelling.
            # One whose level is not on record yet is not put on the levelling road either, until the game has told us.
            if cls[i][1] == 'questie class limit' and (level >= 58 or not level or q.get('quest_info_id') == 81):
                endgame = True
            tagged[i]['class'] = {'classes': [cls[i][0]], 'tier': 'endgame' if endgame else 'core', 'how': cls[i][1], 'teaches_spell_ids': teaches}
        if MOUNT_NAME.search(name) or (i in cls and MOUNT_TEXT.search(blob)) or RIDING_TEXT.search(blob):
            tagged[i]['mount'] = {'tier': 'epic' if level >= 60 else 'basic'}
        if q.get('category_id') in PROF_SORT:
            tagged[i]['profession'] = {'profession': PROF_SORT[q['category_id']], 'how': 'profession category', 'optional': bool(q.get('repeatable'))}
        m = re.match(r'Camping 101: (.+)$', name)
        if m:
            tagged[i]['profession'] = {'profession': m.group(1), 'how': 'camping lesson', 'optional': False}
            tagged[i]['feature'] = {'feature': 'camping', 'step': 'profession lesson'}
        elif q.get('category_id') == CAMPING_SORT:
            tagged[i]['feature'] = {'feature': 'camping', 'step': 'introduction' if name == 'The Great Outdoors' else 'follow-up'}
        if name.startswith("Craftsman's Writ"):
            tagged[i].setdefault('profession', {'profession': None, 'how': "craftsman's writ", 'optional': True})
        if SPECIALISATION.search(name) and 'profession' not in tagged[i]:
            tagged[i]['profession'] = {'profession': None, 'how': 'specialisation, by title', 'optional': False}
        if ACCESS.search(name + ' ' + (t.get('objective') or '')) and not name.startswith("Craftsman's Writ"):
            tagged[i]['access'] = {'note': 'attunement or key; candidate, matched by wording'}

    # Class-mount lines: if a chain of one class's quests contains a mount quest, the whole chain is that mount's quest line.
    for c in chains:
        ids = [i for i in c['quest_ids'] if i in quests]
        if any('mount' in tagged.get(i, {}) for i in ids) and all(i in cls for i in ids):
            for i in ids:
                tagged[i].setdefault('mount', {'tier': 'epic' if (quests[i].get('level') or 0) >= 60 else 'basic', 'via_chain': True})
    return {i: k for i, k in tagged.items() if k}
