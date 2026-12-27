"""Checks of expansions/burn-mode/vendors.py that need no network, no GPT and no Gemini, with settings in a throwaway folder."""
import argparse, json, os, subprocess, sys, tempfile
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


way, real_git = [], v.git   # how the last repository was read


def goes_out(repo, vendor='gpt', info=None):
    """True when the script would go on to fetch the repository. GitHub is not asked: info is its answer."""
    def read(path):
        if info is None:
            raise Reached(path)
        return info
    way.clear()
    v.signed = lambda path: way.append('signed in') or read(path)
    v.anonymous = lambda path: way.append('anonymous') or read(path)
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
       'work without a full path': GOOD | {'work': 'burn'}, 'work inside the config folder': GOOD | {'work': str(config / 'x')}, 'work above it': GOOD | {'work': str(root)}, 'work in the home folder': GOOD | {'work': str(v.real_home())}}
for name, s in bad.items():
    settings(s)
    check(bool(v.BROKEN) and not goes_out('open') and not goes_out('closed'), f'{name}: refuses everything, also what is right in the file')

settings(GOOD)
check(goes_out('open') and goes_out('me/open') and goes_out('closed') and goes_out('theirs') and goes_out('friend/theirs'), 'what the user named goes on')
check([goes_out(r) and way[0] for r in ['open', 'closed', 'theirs']] == ['anonymous', 'signed in', 'signed in'], 'an open repository is read without signing in, so it cannot be a closed one')
check(not any(goes_out(r) for r in ['someone/open', '../open', 'C:/x/open', 'me/theirs', 'someone/theirs', 'unknown', '']), 'another owner, a path, an unknown name: refused')
check(not goes_out('theirs', 'gemini') and goes_out('open', 'gemini'), "someone else's repository goes only to the vendor it was allowed for")
check(not goes_out('open', info={'private': True, 'full_name': 'me/open'}), 'a "public" repository that turned private: refused')
check(not goes_out('closed', info={'private': True, 'full_name': 'me/new-name'}), 'a renamed repository: refused')

pointer.write_text(json.dumps({'configDir': 'my-settings'}))
settings(GOOD)
check(bool(v.BROKEN) and not goes_out('open'), 'a config folder without a full path: refused')
pointer.write_text(json.dumps({'configDir': str(config)}))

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
for name, text, ok in [('ok.txt', 'in: 12345-67890, out: AB123, 2027-01-15 10:30', True), ('key.txt', 'ghp_' + 'a1' * 15, False), ('phone.txt', 'call +44 20 7946 0958', False), ('phone2.txt', '+7 (999) 123-45-67', False),
                       ('mail.txt', 'someone@example.com', False), ('.env.local', 'A=1', False), ('home.txt', str(v.real_home()), False), ('config.txt', str(config), False), ('name.txt', 'by anna example', False), ('listed.txt', 'the quiet project', False)]:
    (here / name).write_text(text)
    check(refused(v.examples, [here / name], 1000) != ok, f'example {name}: {"passes" if ok else "refused"}')
check(all(refused(v.examples, [p], 1000) for p in [Path(__file__), here / '..' / 'x.txt', root / 'names.json']), 'examples from another folder: refused')
(here / 'big.txt').write_text('x' * 600)
check(refused(v.examples, [here / 'big.txt'], 1000), 'examples that are too large: refused')
check(not refused(v.check_brief, 'Review this change.') and all(refused(v.check_brief, b) for b in ['see ' + str(v.real_home()), 'like in agent-config', 'key sk-' + 'a' * 30, 'x' * 9000, 'ask bob@example.com', 'call +7 999 123 45 67']), 'a brief with a path, a key, an e-mail address, a phone number or too much text: refused')
home, v.real_home = v.real_home, lambda: Path('Q:/people/someone')
v.CONFIG = Path('Q:/quiet/folder')
check(refused(v.check_brief, 'see Q:\\people\\someone\\x') and refused(v.check_brief, 'see q:/quiet/folder/x') and not refused(v.check_brief, 'see Q:/other'), 'the home folder and the config folder are looked for wherever they are')
v.real_home = home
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

# what is taken out of a repository: a real one, only its address is changed to a folder here
settings(GOOD)
repo = root / 'closed'
def g(*a): return subprocess.run(['git', '-C', str(repo), '-c', 'user.name=t', '-c', 'user.email=t@example.invalid', '-c', 'core.autocrlf=false', *a], check=True, capture_output=True, text=True).stdout.strip()
def commit(files, gone=()):
    for name, text in files.items():
        (repo / name).parent.mkdir(parents=True, exist_ok=True); (repo / name).write_text(text)
    for name in gone: (repo / name).unlink()
    g('add', '-A', '-f'); g('commit', '-q', '-m', 'x'); return g('rev-parse', 'HEAD')
repo.mkdir(); g('init', '-q', '-b', 'main'); g('config', 'uploadpack.allowAnySHA1InWant', 'true')
base = commit({'app.py': 'print(1)\n', '.env': 'HIDDEN-0=1\nA=1\nB=2\nC=3\n'})
v.git = lambda folder, *a, signed_in=False: real_git(folder, *((*a[:-1], repo.as_uri()) if a[:2] == ('remote', 'add') else a), signed_in=signed_in)
number = 0
def take(head=None, start=base, globs=None):
    global number
    number += 1; folder = root / f'take{number}'; folder.mkdir()
    info = {'private': True, 'full_name': 'me/closed', 'default_branch': 'main'}
    v.signed = lambda path: {'title': 't', 'body': '', 'head': {'sha': head}, 'base': {'sha': start}} if '/pulls/' in path else info
    return v.material('closed', 1 if head else None, globs, folder, 100_000)
names = ['.env', '.ENV.local', 'prod.env', 'deep/.env.d/db', 'deep/server.PEM', 'id_rsa', '.npmrc']
head = commit({'app.py': 'print("SEEN")\n'} | {n: f'HIDDEN-{i}\n' for i, n in enumerate(names)})
text, about = take(head)
check('SEEN' in text and 'HIDDEN' not in text, 'a pull request: .env and key files stay out of the diff and of the whole files, in any case and folder')
text, about = take(globs=['*'])
check('SEEN' in text and 'HIDDEN' not in text and set(names) <= set(about['left_out']), '--files: the same, and they are named as left out')
renamed = commit({'settings.txt': 'HIDDEN-0=1\nA=1\nB=2\nC=3\n'}, ['.env'])
check(refused(take, renamed, base), 'an .env file under another name in the pull request: refused')
key = commit({'app.py': 'KEY = "ghp_' + 'a1' * 15 + '"\n'}, ['settings.txt'])
check(refused(take, key, renamed) and refused(take, None, None, ['app.py']), 'a key in the code of a closed repository: refused')
commit({'app.py': 'print(2)\n', 'my/setup.md': 'x'})
check(refused(take, None, None, ['app.py']), 'a repository that holds a config folder under any name: refused')

# a tool that worked: the answer is thrown away and logged, and the vendor waits for a new probe
settings(GOOD | {'work': str(root / 'work')})
v.WORK.mkdir(); v.PROBED.write_text('{"gpt": "x"}'); (root / 'task.md').write_text('Review this.')
v.limits_of, v.time.sleep = lambda vendor: 'x', lambda s: None
v.material = lambda *a: ('code', {'repo': 'closed', 'pr': 1, 'head': '0' * 40, 'files': 1, 'left_out': []})
calls = []
def limits():
    calls.append(1)
    if len(calls) > 1: raise ValueError('no answer')
    return {'week': {'used': 1, 'resets': v.time.time() + 86400}, 'short': None, 'paid': False}
v.LIMITS = {'gpt': limits}
def ask(vendor, *a): v.forget(vendor); return 'SECRET ANSWER', {}, {'shell'}
v.ask = ask
a = argparse.Namespace(vendor='gpt', repo='closed', pr=1, files=None, examples=[], task=str(root / 'task.md'), out=str(root / 'out.md'), effort='low', minutes=1, dry_run=False)
check(refused(v.run, a) and (root / 'out.md').read_text() == '' and '"tools": ["shell"]' in v.LOG.read_text() and v.PROBED.read_text() == '{}', 'a tool got through: no answer, a line in the log, no work until a new probe, also when the limits cannot be read')
os.environ['MY_API_KEY'] = os.environ['GH_TOKEN'] = 'x'
check(not {'MY_API_KEY', 'GH_TOKEN'} & set(v.clean_env()), "the vendor's program gets no keys from the environment")

v.remove(root)
print(f'\n{len(failed)} FAILED' if failed else '\nall ok')
sys.exit(bool(failed))
