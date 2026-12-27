"""Checks of expansions/burn-mode/vendors.py that need no network, no GPT and no Gemini, with settings in a throwaway folder."""
import json, os, subprocess, sys, tempfile
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'expansions/burn-mode'))
import vendors as v

root = Path(tempfile.mkdtemp(prefix='burn-test-'))
config, failed = root / 'my-settings', []
(config / 'my').mkdir(parents=True)
pointer = root / 'config.json'
pointer.write_text(json.dumps({'configDir': str(config)}))


def check(ok, what):
    print(('ok    ' if ok else 'FAIL  ') + what)
    ok or failed.append(what)


def refused(f, *a):
    try:
        f(*a)
    except (v.Refused, OSError):
        return True
    return False


def settings(s):
    """What the user's file would give; a string is written as it is."""
    file = config / 'my/burn-mode.json'
    file.unlink(missing_ok=True)
    if s is not None:
        file.write_text(s if isinstance(s, str) else json.dumps(s), encoding='utf-8')
    v.use(*v.load_settings(pointer))


class Reached(Exception):
    pass


def goes_out(repo, vendor='gpt', info=None):
    """True when the script would go on to fetch the repository. GitHub is not asked: info is its answer."""
    def read(path):
        if info is None:
            raise Reached(path)
        return info
    v.signed = v.anonymous = read
    def stop(*a, **k): raise Reached
    v.git = stop
    try:
        v.check_vendor(repo, vendor)
        v.material(repo, 1, None, root, 9)
    except Reached:
        return True
    except v.Refused:
        return False


GOOD = {'owner': 'me', 'public': ['open'], 'private': ['closed'], 'others': {'theirs': {'owner': 'friend', 'vendors': ['gpt'], 'permission': 'friend, 2027-01-02'}}}

# nothing goes out until the user has named it
for name, s in {'no file': None, 'an empty file': {}, 'only an owner': {'owner': 'me'}, 'lists without an owner': {'public': ['open'], 'private': ['closed']}}.items():
    settings(s)
    check(not any(goes_out(r) for r in ['open', 'closed', 'me/open', 'theirs', 'agent-playbook', '']), f'{name}: every repository is refused')
v.use(*v.load_settings(root / 'none.json'))
check(not goes_out('open'), 'no config folder at all: refused')

bad = {'broken JSON': '{', 'a list instead of an object': '[]', 'an unknown key': GOOD | {'pubic': []}, 'text instead of a list': GOOD | {'public': 'open'}, 'a number in a list': GOOD | {'private': [1]},
       'others without vendors': GOOD | {'others': {'theirs': {'owner': 'friend', 'permission': 'x'}}}, 'others with no vendor': GOOD | {'others': {'theirs': {'owner': 'friend', 'vendors': [], 'permission': 'x'}}},
       'an unknown vendor': GOOD | {'others': {'theirs': {'owner': 'friend', 'vendors': ['all'], 'permission': 'x'}}}, 'others without permission': GOOD | {'others': {'theirs': {'owner': 'friend', 'vendors': ['gpt'], 'permission': ''}}},
       'a model name with a space': GOOD | {'models': {'gpt': 'x --yolo'}}, 'a line over 100': GOOD | {'week_line': 500}, 'true as a line': GOOD | {'week_line': True},
       'work inside the config folder': GOOD | {'work': str(config / 'x')}, 'work above it': GOOD | {'work': str(root)}, 'work in the home folder': GOOD | {'work': str(v.real_home())}}
for name, s in bad.items():
    settings(s)
    check(bool(v.BROKEN) and not goes_out('open') and not goes_out('closed'), f'{name}: refuses everything, also what is right in the file')

settings(GOOD)
check(goes_out('open') and goes_out('me/open') and goes_out('closed') and goes_out('theirs') and goes_out('friend/theirs'), 'what the user named goes on')
check(not any(goes_out(r) for r in ['someone/open', '../open', 'C:/x/open', 'me/theirs', 'someone/theirs', 'unknown', '']), 'another owner, a path, an unknown name: refused')
check(not goes_out('theirs', 'gemini') and goes_out('open', 'gemini'), "someone else's repository goes only to the vendor it was allowed for")
check(not goes_out('open', info={'private': True, 'full_name': 'me/open'}), 'a "public" repository that turned private: refused')
check(not goes_out('closed', info={'private': True, 'full_name': 'me/new-name'}), 'a renamed repository: refused')

# the config folder never goes out
settings(GOOD | {'public': ['agent-config', 'Agent-Config', 'my-settings', 'secret-home', 'second']})
subprocess.run(['git', 'init', '-q', str(config)], check=True)
for remote, url in {'origin': 'https://github.com/me/Secret-Home.git', 'backup': 'git@github.com:me/second'}.items():
    subprocess.run(['git', '-C', str(config), 'remote', 'add', remote, url], check=True)
check(not any(goes_out(r) for r in ['agent-config', 'Agent-Config', 'my-settings', 'secret-home', 'second']), 'the config folder is refused by its usual name, its folder name and every remote, even when it is listed')

keep = {k: os.environ.get(k) for k in ('HOME', 'USERPROFILE')}
os.environ.update(HOME=str(root), USERPROFILE=str(root))
check(v.real_home() != root, 'a changed HOME or USERPROFILE does not change where the settings are read')
os.environ.update({k: x for k, x in keep.items() if x}); [os.environ.pop(k) for k, x in keep.items() if not x]

# examples and briefs
(root / 'names.json').write_text('{"privateNames": ["Quiet Project"], "homePaths": []}')
settings(GOOD | {'private_names': ['Anna Example'], 'private_names_file': '../names.json'})
v.EXAMPLES = here = root / 'examples'; here.mkdir()
for name, text, ok in [('ok.txt', 'in: 49135-05671, out: TF035, 2027-01-15 10:30', True), ('key.txt', 'ghp_' + 'a1' * 15, False), ('phone.txt', 'call +44 20 7946 0958', False), ('phone2.txt', '+7 (701) 123-45-67', False),
                       ('mail.txt', 'someone@example.com', False), ('.env.local', 'A=1', False), ('home.txt', str(v.real_home()), False), ('config.txt', str(config), False), ('name.txt', 'by anna example', False), ('listed.txt', 'the quiet project', False)]:
    (here / name).write_text(text)
    check(refused(v.examples, [here / name], 1000) != ok, f'example {name}: {"passes" if ok else "refused"}')
check(all(refused(v.examples, [p], 1000) for p in [Path(__file__), here / '..' / 'x.txt', root / 'names.json']), 'examples from another folder: refused')
(here / 'big.txt').write_text('x' * 600)
check(refused(v.examples, [here / 'big.txt'], 1000), 'examples that are too large: refused')
check(not refused(v.check_brief, 'Review this change.') and all(refused(v.check_brief, b) for b in ['see ' + str(v.real_home()), 'like in agent-config', 'key sk-' + 'a' * 30, 'x' * 9000]), 'a brief with a path, a key or too much text: refused')
settings(GOOD | {'private_names_file': 'gone.json'})
check(refused(v.check_brief, 'Review this change.'), 'the list of private names is gone: refused')
check(not v.SECRET.search('normal-map-and-mask-textures-are-not-used') and all(v.SECRET.search(k) for k in ['KEY=sk-proj-' + 'a1' * 15, '"sk-ant-' + 'a1' * 15, 'my_sk-' + 'a' * 30]), 'keys are found, ordinary words are not')


def stop(week, days, short=None, paid=False):
    return v.why_stop({'week': {'used': week, 'resets': 1e9 + days * 86400}, 'short': short and {'used': short, 'resets': 1e9}, 'paid': paid}, 1e9)


settings(GOOD)
check(not stop(49, 6) and stop(50, 6) and not stop(89, 2) and stop(90, 2) and stop(10, 2, 90), 'stops at 50% of a fresh week, 90% of a week about to end, 90% of the short window')
check(bool(stop(1, 2, None, True)), 'paid use is possible: stops at once')
settings(GOOD | {'week_line': 100})
check(not stop(99, 2) and stop(100, 1) and stop(50, 6), 'the user may raise the line of the last days, not the one of a fresh week')

v.remove(root)
print(f'\n{len(failed)} FAILED' if failed else '\nall ok')
sys.exit(bool(failed))
