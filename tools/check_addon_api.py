"""Check every game call the addon makes against the Forever client's own exported interface code.

For each thing the addon's Lua relies on, look for evidence in the export
(F:\\...\\_forever_\\BlizzardInterfaceCode and BlizzardInterfaceArt):
  C_Namespace.Function   documented in Blizzard_APIDocumentationGenerated
  global functions       documented, or defined or called in Blizzard's own Lua
  events                 documented as an event (LiteralName)
  frame templates, fonts defined in Blizzard's XML
  textures               the .blp file exists in the art export
  widget methods         documented as a script-object function, or defined on a Blizzard mixin
  global frames          named in Blizzard's XML or assigned in Blizzard's Lua
Exits with an error if anything has no evidence, so it can gate a release.
"""
import pathlib
import re
import sys

BASE = pathlib.Path(__file__).resolve().parents[1]
ADDON = BASE / 'addon' / 'Delphi'
def game_dir():
    """The Forever client's folder: tools/local.json ({"game": "..."}, kept out of git), or WOW_FOREVER_DIR, or the usual place."""
    import json
    import os
    local = pathlib.Path(__file__).resolve().parent / 'local.json'
    if local.exists():
        return pathlib.Path(json.loads(local.read_text(encoding='utf-8'))['game'])
    return pathlib.Path(os.environ.get('WOW_FOREVER_DIR') or r'C:\Program Files (x86)\World of Warcraft\_forever_')


GAME = game_dir()
CODE = GAME / 'BlizzardInterfaceCode' / 'Interface' / 'AddOns'
ART = GAME / 'BlizzardInterfaceArt'
LUA_BUILTIN = set('assert error ipairs math next pairs pcall select string table tonumber tostring type unpack setmetatable getmetatable rawget rawset'.split())
# Methods on plain Lua values (strings, tables) and on our own objects, not on game widgets.
NOT_WIDGET = set('format lower match gsub sub find rep upper len byte'.split())
# Another addon's names that Delphi reads: which addon, and what in its files shows the name is really there.
OTHER_ADDONS = {
    'DUIQuestFrame': ('DialogueUI', r'name="DUIQuestFrame"'),               # DialogueUI's quest window
    'ContentFrame': ('DialogueUI', r'self\.ContentFrame, "DUIDialogOptionButtonTemplate"'),   # the frame its quest rows are children of
    # Enhanced Quest Tracker: its own tracker frame, which the quest list hangs under when it stands in for the game's.
    'EnhancedQuestTrackerFrame': ('EnhancedQuestTracker', r'"EnhancedQuestTrackerFrame"'),
    # Masque (its wiki: Masque-API, Group-API): found through LibStub, a group of buttons, a button added to it.
    'LibStub': ('Masque', r'\bLibStub\b'),
    'Group': ('Masque', r':Group\('),
    'AddButton': ('Masque', r':AddButton\('),
    # EllesmereUI (SKINNING_API.md in its repository): register a skin, be handed its tools.
    'EllesmereUI': ('EllesmereUI', r'\bEllesmereUI\b'),
    'RegisterSkin': ('EllesmereUI', r'RegisterSkin'),
    'SquareIcon': ('EllesmereUI', r'SquareIcon'),
    'Font': ('EllesmereUI', r'\bFont\b'),
}


def main():
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    if not CODE.exists():
        sys.exit(f'no interface export at {CODE}; run exportInterfaceFiles code in the game console')
    src = {f.name: f.read_text(encoding='utf-8') for f in sorted(ADDON.glob('*.lua')) if f.name != 'Data.lua'}
    code = '\n'.join(re.sub(r'--[^\n]*', '', s) for s in src.values())           # comments out of the way

    lua, xml = [], []
    for f in CODE.rglob('*'):
        if f.suffix.lower() == '.lua':
            lua.append(f.read_text(encoding='utf-8', errors='replace'))
        elif f.suffix.lower() == '.xml':
            xml.append(f.read_text(encoding='utf-8', errors='replace'))
    docs = '\n'.join(f.read_text(encoding='utf-8', errors='replace') for f in (CODE / 'Blizzard_APIDocumentationGenerated').glob('*.lua'))
    all_lua, all_xml = '\n'.join(lua), '\n'.join(xml)

    # documented functions per namespace, and bare
    documented = set()
    for block in re.split(r'\n(?=local \w+ =\s*\n?\{)', docs):
        ns = re.search(r'Namespace = "(\w+)"', block)
        for name in re.findall(r'Name = "(\w+)",\s*Type = "Function"', block):
            documented.add((ns.group(1) + '.' if ns else '') + name)
            documented.add('.' + name)                                             # as a method or bare name
    events = set(re.findall(r'LiteralName = "([A-Z_]+)"', docs))
    defined_methods = set(re.findall(r'function [\w.]+[:.](\w+)\s*\(', all_lua))
    defined_globals = set(re.findall(r'^function (\w+)\s*\(', all_lua, flags=re.M)) | set(re.findall(r'^(\w+)\s*=', all_lua, flags=re.M))
    called_globals = set(re.findall(r'(?<![.:\w])(\w+)\s*\(', all_lua))
    xml_names = set(re.findall(r'\bname="(\w+)"', all_xml))
    parent_keys = set(re.findall(r'\bparentKey="(\w+)"', all_xml))               # a frame's named parts (ObjectiveTrackerFrame.NineSlice)
    ui_global_refs = set(re.findall(r'(?<![.:\w])([A-Z]\w+)[.:]', all_lua))
    # Text constants (UNKNOWNOBJECT, RETRIEVING_DATA) are defined in a strings file the export leaves out; Blizzard's own
    # code reading them is the evidence.
    constants_read = set(re.findall(r'(?<![.:\w"])([A-Z][A-Z0-9_]{3,})\b(?!\s*[\(=])', all_lua))

    problems, rows = [], []

    def check(kind, name, ok, how):
        rows.append((kind, name, 'ok' if ok else 'NO EVIDENCE', how if ok else ''))
        if not ok:
            problems.append(f'{kind}: {name}')

    for ns, fn in sorted(set(re.findall(r'\b(C_\w+)\.(\w+)', code))):
        check('namespace call', f'{ns}.{fn}', f'{ns}.{fn}' in documented, 'documented')

    local_names = set(re.findall(r'\blocal function (\w+)', code)) | set(re.findall(r'\blocal ([\w, ]+?)\s*=', code))
    # A local declared ahead of its definition ("local Step", and "Step = function" further down).
    local_names |= set(re.findall(r'^[ \t]*local ([\w, ]+?)[ \t]*(?:--[^\n]*)?\r?$', code, re.M))
    local_names = {n.strip() for group in local_names for n in group.split(',')}
    # Function parameters are local names too (a function handed in and then called).
    local_names |= {p.strip() for params in re.findall(r'\bfunction\b[^\n(]*\(([^)]*)\)', code) for p in params.split(',') if p.strip() and p.strip() != '...'}
    # Looked for with the text inside quotes taken out: a chat line such as "...the way Delphi knows (%s)" is not a call.
    unquoted = re.sub(r'"(?:\\.|[^"\\\n])*"', '""', code)
    for g in sorted(set(re.findall(r'(?<![.:\w"])([A-Za-z_]\w*)\s*\(', unquoted))):
        if g in LUA_BUILTIN or g in local_names or g in ('function', 'if', 'and', 'or', 'not', 'while', 'for', 'return', 'elseif', 'until', 'in'):
            continue
        how = 'documented' if '.' + g in documented else 'defined in Blizzard Lua' if g in defined_globals else 'called by Blizzard Lua' if g in called_globals else None
        check('global function', g, bool(how), how)

    # Every game global the linter is told the addon reads (addon/.luacheckrc). This catches functions that are passed as
    # values and never called directly, such as call(UnitXPMax, "player").
    rc = (BASE / 'addon' / '.luacheckrc').read_text(encoding='utf-8')
    declared = set(re.findall(r'"(\w+)"', re.search(r'\nread_globals = \{(.*?)\n\}', rc, flags=re.S).group(1)))
    used = set(re.findall(r'(?<![.:\w"])([A-Za-z_]\w*)\b', code))
    for g in sorted(declared):
        if g.startswith('C_') or g in OTHER_ADDONS:
            continue                                # its functions are checked one by one above; another addon's name, further down
        if g not in used:
            check('declared but unused', g, False, None)
            continue
        how = ('documented' if '.' + g in documented else 'named in Blizzard XML' if g in xml_names else 'defined in Blizzard Lua' if g in defined_globals
               else 'called by Blizzard Lua' if g in called_globals else 'used by Blizzard Lua' if g in ui_global_refs
               else 'text constant read by Blizzard Lua' if g in constants_read else None)
        check('game global', g, bool(how), how)
    own = {'D', 'UI', 'DelphiDB'}
    # Text inside quotes is not code: a texture path such as "...Icon_3:12:12" must not read as a global being indexed.
    bare = re.sub(r'"(?:\\.|[^"\\\n])*"', '""', code)
    for g in sorted(set(re.findall(r'(?<![.:\w"])([A-Z]\w+)[.:]\w', bare)) - own - declared - local_names):
        check('undeclared global', g, False, None)                               # anything here should be added to .luacheckrc and checked

    for e in sorted(set(re.findall(r'function events\.([A-Z_]+)\s*\(', code))):
        check('event', e, e in events, 'documented')

    for t in sorted(set(re.findall(r'CreateFrame\([^)]*?,\s*"(\w+Template\w*|UIPanelCloseButton)"\)', code))):
        check('frame template', t, t in xml_names, 'defined in Blizzard XML')
    for font in sorted(set(re.findall(r'"(GameFont\w+|ObjectiveTracker\w+Font)"', code))):
        check('font', font, font in xml_names, 'defined in Blizzard XML')
    for tex in sorted(set(re.findall(r'"(Interface\\\\[^"]+)"', code))):
        path = ART / (tex.replace('\\\\', '\\') + '.blp')
        check('texture', tex.replace('\\\\', '\\'), path.exists(), 'file in art export')

    # Named pieces of the game's art (atlases). The export holds no list of them; Blizzard's own files naming one is the evidence.
    blizzard_text = (all_xml + all_lua).lower()
    for atlas in sorted(set(re.findall(r'"((?:UI|ui)-[Qq]uest[Tt]racker[\w-]+)"', code))):
        check('atlas', atlas, '"' + atlas.lower() + '"' in blizzard_text, 'named in Blizzard XML or Lua')

    # The game's enumerations (Enum.MinimapTrackingFilter.TrivialQuests): the enumeration and the value must both be documented,
    # the value inside that enumeration's own table. They are then out of the way of the method check below.
    enum_names = set()
    for enum, value in sorted(set(re.findall(r'\bEnum\.(\w+)\.(\w+)', code))):
        block = re.search(r'Name = "%s",\s*Type = "Enumeration".*?\n\t\t\},' % re.escape(enum), docs, flags=re.S)
        check('enumeration value', f'Enum.{enum}.{value}', bool(block and re.search(r'Name = "%s"' % re.escape(value), block.group(0))), 'documented')
        enum_names |= {enum, value}
    for enum in sorted(set(re.findall(r'\bEnum\.(\w+)\b(?!\.)', code)) - enum_names):
        check('enumeration', f'Enum.{enum}', bool(re.search(r'Name = "%s",\s*Type = "Enumeration"' % re.escape(enum), docs)), 'documented')
        enum_names.add(enum)

    # Called as a method, or read as a field anywhere in a chain (f.StartMoving, WorldMapFrame.GetCanvas, a.b.Method).
    # (Fields are looked for with the text inside quotes taken out: "EditMode.Enter" is an announcement's name, not a field.)
    methods = set(re.findall(r':(\w+)\s*\(', code)) | set(re.findall(r'(?<=[\w\]\)])\.([A-Z]\w+)\b(?!\s*=[^=])', bare))
    methods -= enum_names
    # Names the addon defines itself: its own functions and the fields it assigns.
    ours = set(re.findall(r'function \w+(?:\.\w+)*[.:](\w+)\s*\(', code)) | set(re.findall(r'\.(\w+)\s*=[^=]', code))
    namespace_functions = {fn for _, fn in re.findall(r'\b(C_\w+)\.(\w+)', code)}        # checked one by one above
    # Some objects (the tooltip) have methods written in the client itself, with no documentation table and no Lua definition.
    # Blizzard's own code calling the method is the evidence then.
    called_methods = set(re.findall(r':(\w+)\s*\(', all_lua))
    # Names that belong to another addon Delphi works alongside, not to the game. Each is checked against that addon's own
    # installed files; if the addon is not installed here it cannot be checked, which is said but does not fail the run
    # (the addon's code guards every one of these and falls back when they are missing).
    for name, (other, pattern) in sorted(OTHER_ADDONS.items()):
        if name not in methods and name not in used:
            continue
        folder = GAME / 'Interface' / 'AddOns' / other
        if not folder.exists():
            rows.append(("another addon's name", name, 'not checked', f'{other} is not installed here'))
            continue
        found = any(re.search(pattern, f.read_text(encoding='utf-8', errors='replace')) for f in folder.rglob('*') if f.suffix.lower() in ('.lua', '.xml'))
        check("another addon's name", name, found, f"found in {other}'s files")
    for m in sorted(methods - NOT_WIDGET - ours - namespace_functions - declared - set(OTHER_ADDONS)):       # declared game globals are checked above
        how = ('documented' if '.' + m in documented else 'defined on a Blizzard mixin' if m in defined_methods else 'called as a method by Blizzard Lua' if m in called_methods
               else 'a named part of a Blizzard frame (parentKey)' if m in parent_keys else None)
        check('widget method', m, bool(how), how)

    width = max(len(r[1]) for r in rows)
    kind = None
    for r in rows:
        if r[0] != kind:
            kind = r[0]
            print(f'\n{kind}')
        print(f'  {r[1]:<{width}}  {r[2]:<12} {r[3]}')
    print(f'\n{len(rows)} checked, {len(problems)} without evidence')
    if problems:
        sys.exit('no evidence for: ' + '; '.join(problems))


if __name__ == '__main__':
    main()
