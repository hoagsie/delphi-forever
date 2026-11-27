"""Rebuild everything from the inputs: Efficient Games data (data/raw/eg-link), QuestieDB (data/raw/questiedb), what the game
itself said (data/game, from /delphi scrape via ingest_game.py) and our annotations (data/annotations).

  build.py            base -> QuestieDB -> chains -> catalogue (healed)
  build.py refresh    first fetch the newest Efficient Games data and QuestieDB, then build

Nothing here calls a model. When data/final/to-read.json lists new quests, run reading_packets.py for a reading pass.
"""
import pathlib
import subprocess
import sys

TOOLS = pathlib.Path(__file__).parent

if __name__ == '__main__':
    steps = (['retrieve.py latest', 'retrieve_questie.py latest'] if sys.argv[1:] == ['refresh'] else []) + ['build_eg.py', 'build_questie.py', 'rebuild_chains.py', 'finalize.py', 'build_professions.py']
    for step in steps:
        print(f'\n=== {step}', flush=True)
        name, *args = step.split()
        if subprocess.run([sys.executable, '-I', str(TOOLS / name), *args]).returncode:
            sys.exit(f'{step} failed; stopped')
