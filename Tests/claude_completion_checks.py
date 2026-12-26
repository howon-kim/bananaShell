"""Exercise launcher settings and completion hook without launching Claude."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

support = Path(__file__).resolve().parents[1] / 'Sources/PromptSupport'
with tempfile.TemporaryDirectory(prefix='banana completion ') as temp:
    root = Path(temp)
    env = dict({k: v for k, v in os.environ.items() if k not in ('CLAUDE_CODE_SESSION_KIND', 'CLAUDE_JOB_DIR')}, CLAUDE_CONFIG_DIR=str(root / 'config'),
               BANANA_LIMITS_BASE=str(root / 'limits-12345678-1234-1234-1234-123456789ABC'))
    fake = root / 'fake-claude'
    fake.write_text('#!/usr/bin/python3\nimport json,sys\nprint(json.dumps(sys.argv[1:]))\n')
    fake.chmod(0o700)
    def launch(*args):
        return json.loads(subprocess.check_output(['/bin/sh', str(support / 'claude-launch.sh'), str(fake), *args], env=env, cwd=root))
    args = launch('hello')
    settings = json.loads(args[1])
    assert {'Stop', 'SessionStart'} <= settings['hooks'].keys() and 'statusLine' in settings
    context = lambda path: subprocess.check_output(['/bin/sh', str(support / 'claude-context.sh')], env=dict(env, PATH=path), text=True)
    assert 'banana keys add' in context('/usr/bin:/bin:' + str(support / 'bin')) and context('/usr/bin:/bin') == ''
    (root / 'config').mkdir()
    (root / 'config/settings.json').write_text('{"statusLine":{"type":"command","command":"custom"}}')
    assert 'statusLine' not in json.loads(launch()[1])
    assert 'Stop' in json.loads(launch()[1])['hooks']
    for args in [('--settings', 'custom.json'), ('--print', 'hello'), ('--bare',), ('--version',)]:
        assert launch(*args) == list(args)
    def hook(payload):
        result = subprocess.run(['/bin/sh', str(support / 'claude-completed.sh')], input=payload, text=True, env=env, capture_output=True)
        assert result.returncode == 0 and not result.stdout
    hook('invalid')
    hook(json.dumps({'hook_event_name':'StopFailure'}))
    hook(json.dumps({'hook_event_name':'Stop', 'session_crons':[{'id':'1'}]}))
    assert not (root / 'completions').exists()
    # Background work still running: counted, but marked to skip the alert.
    hook(json.dumps({'hook_event_name':'Stop', 'background_tasks':[{'status':'running'}]}))
    file, = (root / 'completions').glob('*.json')
    assert json.loads(file.read_text())['quiet'] is True
    file.unlink()
    for _ in range(2):
        hook(json.dumps({'hook_event_name':'Stop', 'last_assistant_message':'private response'}))
    files = list((root / 'completions').glob('*.json'))
    assert len(files) == 2
    for file in files:
        event = json.loads(file.read_text())
        assert set(event) == {'pane','timestamp','source','summary'}
        assert event['source'] == 'claude' and event['summary'] == 'private response'
        assert file.stat().st_mode & 0o777 == 0o600
    for file in files: file.unlink()
    hook(json.dumps({'hook_event_name':'Stop', 'last_assistant_message':'## 제목\n\n**굵게** `code` [링크](http://x)\n```sh\nls\n```\n' + '가' * 300}))
    event = json.loads(next((root / 'completions').glob('*.json')).read_text())
    assert event['summary'].startswith('제목 굵게 code 링크 ls 가') and len(event['summary']) == 200
    next((root / 'completions').glob('*.json')).unlink()
    hook(json.dumps({'hook_event_name':'Stop'}))
    assert 'summary' not in json.loads(next((root / 'completions').glob('*.json')).read_text())
    # A background session reports the terminal showing it, not the inherited one.
    for file in (root / 'completions').glob('*.json'): file.unlink()
    shown = '3b855340-0ee9-4643-a6cf-c507a5eefd44'
    (root / 'config/sessions').mkdir()
    def session(name, **fields): (root / 'config/sessions' / name).write_text(json.dumps(fields))
    session('1.json', pid=os.getpid(), kind='bg', jobId='90a32f8a')
    session('2.json', pid=99999999, parkedJobId='90a32f8a', tmux='banana-00000000-0000-0000-0000-000000000000:@1.%1')
    session('3.json', pid=os.getpid(), parkedJobId='other', tmux='banana-11111111-1111-1111-1111-111111111111:@2.%2')
    session('4.json', pid=os.getpid(), parkedJobId='90a32f8a', tmux='banana-' + shown + ':@15.%15')
    env.update(CLAUDE_CODE_SESSION_KIND='bg', CLAUDE_JOB_DIR=str(root / 'config/jobs/90a32f8a'))
    hook(json.dumps({'hook_event_name':'Stop'}))
    files = list((root / 'completions').glob('*.json'))
    assert len(files) == 1 and json.loads(files[0].read_text())['pane'] == shown
    files[0].unlink()
    # Its usage goes to that terminal's Claude too, never to the inherited path.
    def collect():
        env['BANANA_CLAUDE_LIMITS'] = env['BANANA_LIMITS_BASE'] + '-4242'
        subprocess.run(['/bin/sh', str(support / 'claude-limits.sh')], input=json.dumps({'rate_limits': {'seven_day': {'used_percentage': 5, 'resets_at': 9}}}),
                       text=True, env=env, check=True)
        found = [file.name for file in root.glob('limits-*')]
        for file in root.glob('limits-*'): file.unlink()
        return found
    assert collect() == ['limits-' + shown.upper() + '-' + str(os.getpid())]
    env['CLAUDE_JOB_DIR'] = str(root / 'config/jobs/unseen')
    hook(json.dumps({'hook_event_name':'Stop'}))
    assert not list((root / 'completions').glob('*.json'))
    assert collect() == []
    del env['CLAUDE_CODE_SESSION_KIND'], env['CLAUDE_JOB_DIR']
    assert collect() == ['limits-12345678-1234-1234-1234-123456789ABC-4242']
    # Numbers are dated when they change, not each time an idle Claude sends them again.
    usage = root / 'limits-dated'
    env['BANANA_CLAUDE_LIMITS'] = str(usage)
    def store(five, week):
        limits = {name: {'used_percentage': used, 'resets_at': 9} for name, used in (('five_hour', five), ('seven_day', week)) if used is not None}
        subprocess.run(['/bin/sh', str(support / 'claude-limits.sh')], input=json.dumps({'rate_limits': limits} if limits else {}),
                       text=True, env=env, check=True)
        return json.loads(usage.read_text())
    assert 'updated_at' not in store(None, None)
    first = store(50, 80)['updated_at']
    assert store(50, 80)['updated_at'] == first and store(None, 80)['updated_at'] == first
    after = store(1, 0)
    assert after['updated_at'] > first and after['seven_day'] == {'used_percentage': 0, 'resets_at': 9}
    usage.write_text(json.dumps({'five_hour': {'used_percentage': None, 'resets_at': None}, 'seven_day': {'used_percentage': 84, 'resets_at': 9}}))
    assert 'updated_at' not in store(None, 84) and 'updated_at' in store(None, 85)
    usage.write_text('')
    assert 'updated_at' in store(None, 85)
    usage.unlink()
    env['BANANA_COMPLETION_SOURCE'] = 'test'
    hook(json.dumps({'hook_event_name':'Stop'}))
    assert any(json.loads(f.read_text())['source'] == 'test' for f in (root / 'completions').glob('*.json'))
print('Claude hook checks passed: existing status line, explicit settings, skipped modes, invalid events, background work, background sessions, reply preview, simultaneous completions.')
