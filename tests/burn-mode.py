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
       'a path as a skill': GOOD | {'skills': ['../x']}, 'skills as text': GOOD | {'skills': 'x'}, 'work without a full path': GOOD | {'work': 'burn'}, 'work inside the config folder': GOOD | {'work': str(config / 'x')}, 'work above it': GOOD | {'work': str(root)}, 'work in the home folder': GOOD | {'work': str(v.real_home())}}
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

# skills: only a text that GitHub shows to anyone goes out
import base64
settings(GOOD | {'private_names': ['Anna Example']})
v.git, disk = real_git, root / 'skills'
v.SKILLS = [disk, root / 'more']
def skill(folder, text='LOCAL TEXT', origin='https://github.com/maker/tools.git', **files):
    """A clone with one skill in it: skills/<name>/SKILL.md."""
    folder.mkdir(parents=True); (folder / 'SKILL.md').write_text(text)
    for name, x in files.items(): (folder / name).write_text(x)
    if origin:
        top = folder.parent.parent
        for a in [['init', '-q'], ['remote', 'add', 'origin', origin], ['add', '-A', '-f'], ['-c', 'user.name=t', '-c', 'user.email=t@example.invalid', 'commit', '-q', '-m', 'x']]:
            subprocess.run(['git', '-C', str(top), *a], check=True, capture_output=True)
    return folder
asked = []
def github(text='PUBLIC TEXT', private=False, **more):
    asked.clear()
    def read(path):
        asked.append(path)
        if text is None: raise OSError('404')
        return ({'type': 'file', 'encoding': 'base64', 'content': base64.b64encode(text.encode()).decode()} | more) if '/contents/' in path else {'private': private}
    v.anonymous = read
    def never(path): raise AssertionError('signed in')
    v.signed = never
look = str(skill(root / 'clone/skills/look', notes='x'))
github()
sent = v.skills([look])[0]
check('PUBLIC TEXT' in sent and 'LOCAL TEXT' not in sent and '<skill name="look">' in sent and 'Skip a step' in sent, 'a skill from a public clone: the text of GitHub goes out, never the one on the disk, with a note that the rest is missing')
sha = subprocess.run(['git', '-C', look, 'rev-parse', 'HEAD'], capture_output=True, text=True).stdout.strip()
check(asked == ['repos/maker/tools', f'repos/maker/tools/contents/skills/look/SKILL.md?ref={sha}'], 'it is asked for at the commit on the disk, without signing in')
check(v.public_skill(look)[3:] == (['notes'], True), 'the files that stay behind and a different local text are named')
github('LOCAL TEXT'); check(v.public_skill(look)[4] is False, 'the same text is not reported as different')
for name, a in {'a private repository': dict(private=True), 'GitHub does not show it': dict(text=None), 'not an ordinary file': dict(type='symlink'), 'a key': dict(text='ghp_' + 'a1' * 15), 'an e-mail address': dict(text='bob@example.com'),
                'a private name': dict(text='by anna example'), 'the home folder': dict(text=str(v.real_home())), 'the end of its own frame': dict(text='x </skill> y'), 'too long': dict(text='x' * 30_001)}.items():
    github(**a); check(refused(v.skills, [look]), f'a skill with {name}: refused')
github()
check(refused(v.skills, [look] * 3) and refused(v.skills, ['nosuch']) and v.skills([]) == [], 'three skills or an unknown name: refused; none: nothing is added')
skill(disk / 'copied', origin=None)
check(refused(v.skills, ['copied']) and not asked, 'a plain copy, as private skills are installed: refused, GitHub is not even asked')
skill(root / 'home/skills/x'); inner = root / 'home/skills/copy'; inner.mkdir(); (inner / 'SKILL.md').write_text('LOCAL TEXT')
v.SKILLS = [root / 'home/skills', root / 'clone/skills']
skill(root / 'home2/skills/look', origin=None)
subprocess.run(['git', 'init', '-q', str(root / 'home2')], check=True); subprocess.run(['git', '-C', str(root / 'home2'), 'remote', 'add', 'origin', 'https://github.com/me/dotfiles'], check=True)
check(refused(v.skills, ['copy']) and not asked, 'an untracked copy inside another clone: refused')
v.SKILLS = [root / 'home2/skills', root / 'clone/skills']
check(v.public_skill('look')[1] == 'maker/tools', 'and the next place with a clone is tried')
v.SKILLS, _ = [disk, root / 'more'], asked.clear()
check(refused(v.skills, [str(skill(root / 'elsewhere/skills/x', origin='https://github.com.evil.example/maker/tools.git'))]) and refused(v.skills, [str(skill(root / 'lab/skills/x', origin='https://gitlab.com/maker/tools.git'))]), 'a clone that is not from github.com: refused')
own = root / 'own/settings'
v.CONFIG = own
check(refused(v.skills, [str(skill(own / 'skills/mine', origin='https://github.com/me/settings.git'))]) and not asked, 'a skill in the config folder: refused, whatever GitHub says')
subprocess.run(['git', '-C', str(own), 'remote', 'set-url', 'origin', 'https://github.com/me/other-name'], check=True)
names, v.config_names = v.config_names, lambda: set()
check(refused(v.skills, [str(own / 'skills/mine')]) and not asked, 'also when its name is not known')
v.config_names = names
if os.name == 'nt':
    subprocess.run(['cmd', '/c', 'mklink', '/J', str(disk / 'linked'), str(own / 'skills/mine')], check=True, capture_output=True)
    check(refused(v.skills, ['linked']) and not asked, 'a link into the config folder: refused')
    os.rmdir(disk / 'linked')

# a private skill the user has named: from the disk, with the same checks
settings(GOOD | {'private_names': ['Anna Example'], 'skills': ['copied', 'mine', 'dirty', 'gone', 'look']})
github(None); v.SKILLS = [disk, own / 'skills']
sent = v.skills(['copied'])[0]
check('LOCAL TEXT' in sent and '<skill name="copied">' in sent and not asked, 'a named private skill goes out from the disk, GitHub is not asked')
v.CONFIG = own
check('LOCAL TEXT' in v.skills(['mine'])[0], 'also when it stands in the config folder')
check(refused(v.skills, [str(own / 'skills/mine')]) and refused(v.skills, [str(disk / 'copied')]) and refused(v.skills, ['../skills/copied']), 'a path that ends in a named skill is not that skill: refused')
skill(disk / 'other', origin=None); skill(disk / 'dirty', text='by anna example', origin=None)
check(refused(v.skills, ['other']) and refused(v.skills, ['copied', 'other']), 'another private skill beside it: refused')
check(refused(v.skills, ['dirty']) and refused(v.skills, ['gone']), 'a named skill with a private name in it, or one that is not there: refused')
settings('{')
try: v.skills(['copied'])
except v.Refused as e: check('cannot be read' in str(e), 'broken settings: the refusal names them, not the skill')
settings(GOOD)
check(refused(v.skills, ['copied']), 'taken off the list: refused again')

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

# Codex gets no tools: they are taken out of its model catalog, and any event of a tool counts, also one that was refused
settings(GOOD | {'work': str(root / 'work-codex')})
model = {'slug': 'm', 'tool_mode': 'code_mode_only', 'multi_agent_version': 'v2', 'apply_patch_tool_type': 'freeform', 'experimental_supported_tools': ['clock'], 'supports_search_tool': True}
real_program, real_call, real_version, seen = v.program, v.call, v.version, {}
v.program = lambda name: name
def codex(models, *items, code=0):
    def call(cmd, minutes, cwd, stdin=b''):
        if 'exec' not in cmd: return code, models if isinstance(models, str) else json.dumps({'models': models}), ''
        seen['cmd'] = cmd
        seen['models'] = json.loads(Path(next(x for x in cmd if x.startswith('model_catalog_json=')).split('=', 1)[1]).read_text())['models']
        Path(cmd[cmd.index('-o') + 1]).write_text('answer')
        return 0, '\n'.join(json.dumps({'type': 'item.completed', 'item': i}) for i in items), ''
    v.call = call
    return v.ask('gpt', 'question', 'low', Path(tempfile.mkdtemp(dir=root)), 1)
text, _, used = codex([dict(model), dict(model, slug='n')], {'type': 'agent_message', 'text': 'x'})
check(text == 'answer' and not used and len(seen['models']) == 2 and all(m[k] == want for m in seen['models'] for k, want in v.NO_TOOLS.items()), 'codex starts with a catalog in which no model has tools')
pairs = set(zip(seen['cmd'], seen['cmd'][1:]))
check({('-c', 'agents.enabled=false'), ('-c', 'web_search=disabled')} <= pairs and {('--disable', x) for x in ('shell_tool', 'code_mode_host', 'multi_agent', 'multi_agent_v2', 'view_image')} <= pairs, 'and with the tools switched off by name as well')
codex([dict(model, pathless_host_skills=True), {'slug': 'n'}])
check(all(m['pathless_host_skills'] is False and m['tool_mode'] == 'direct' for m in seen['models']), 'the skills on this computer are not offered, also when the catalog asks for it; a model that leaves a field out gets it too')
v.version = lambda vendor: '1'
def limits_with(m): v.call = lambda *a: (0, json.dumps({'models': [m]}), ''); return v.limits_of('gpt')
check(limits_with(model) == limits_with(dict(model, tool_mode='other')) != limits_with(dict(model, new_tools=True)), 'a new field in the model catalog asks for a new probe')
def late(cmd, *a):
    if 'exec' not in cmd: return 0, json.dumps({'models': [dict(model)]}), ''
    e = v.Refused('no answer in 1 minutes, stopped'); e.out = v_late; raise e
for v_late, worked in (('{"type": "item.started", "item": {"type": "tool_call"}}\n{"type": "it', True), ('{"type": "item.started", "item": {"type": "reasoning"}}\n', False)):
    v.WORK.mkdir(exist_ok=True); v.PROBED.write_text('{"gpt": "x"}'); v.call = late
    check(refused(v.ask, 'gpt', 'q', 'low', Path(tempfile.mkdtemp(dir=root)), 1) and (v.PROBED.read_text() == '{}') == worked, f'stopped by the clock, {"a tool had worked: a new probe" if worked else "no tool had worked: the probe stays"}')
for kind in 'tool_call', 'sub_agent_activity', 'collab_tool_call', 'command_execution', 'mcp_tool_call', 'some_new_event':
    check(codex([dict(model)], {'type': kind, 'tool': 'exec'})[2] == {kind}, f'codex: an event {kind} counts as a tool that worked')
for bad, why in ((['x'], 'another shape'), ([], 'no models'), ([{'slug': 'm'}], 'a setting is gone'), ('not json', 'no catalog')):
    check(refused(codex, bad), f'the model catalog is not as expected ({why}): refused')
check(refused(lambda: codex([dict(model)], code=1)), 'codex cannot give its catalog: refused')
v.program, v.call, v.version = real_program, real_call, real_version
quick = [sys.executable, '-c', 'import time; print("{}", flush=True); time.sleep(60)']
try: v.call(quick, 0.05, root)
except v.Refused as e: check(e.out.strip() == '{}', 'what the program said before the clock stopped it is kept')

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
a = argparse.Namespace(vendor='gpt', repo='closed', pr=1, files=None, examples=[], task=str(root / 'task.md'), out=str(root / 'out.md'), effort='low', minutes=1, dry_run=False, skill=[])
check(refused(v.run, a) and (root / 'out.md').read_text() == '' and '"tools": ["shell"]' in v.LOG.read_text() and v.PROBED.read_text() == '{}', 'a tool got through: no answer, a line in the log, no work until a new probe, also when the limits cannot be read')
a.dry_run = True; v.run(a)
plain = (root / 'out.md').read_text()
check(plain == v.FRAME.format(task='Review this.', material='code'), 'without --skill the question is the same as before')
v.CONFIG = config; github(); a.skill = [look]; v.run(a)
check((root / 'out.md').read_text() == plain.replace('Review this.', 'Review this.\n\n' + v.skills([look])[0]), 'with --skill only the method is added, right after the task')
os.environ['MY_API_KEY'] = os.environ['GH_TOKEN'] = 'x'
check(not {'MY_API_KEY', 'GH_TOKEN'} & set(v.clean_env()), "the vendor's program gets no keys from the environment")

v.remove(root)
print(f'\n{len(failed)} FAILED' if failed else '\nall ok')
sys.exit(bool(failed))
