"""Exercise signed updates in a temporary app with isolated preferences."""
from pathlib import Path
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import contextlib, json, os, plistlib, shutil, subprocess, tempfile, threading, uuid, time

root = Path(__file__).resolve().parent.parent
sdk = root / '.build/Sparkle-2.11.0'
app = Path('Contour.app')
metadata = plistlib.loads((root / app / 'Contents/Info.plist').read_bytes())
version = metadata['CFBundleShortVersionString']
build = metadata['CFBundleVersion']
output = Path('.build/updates') / version
archive = output / f'Contour-{version}-arm64.zip'
feed = output / 'fixture/appcast.xml'
mode = 'valid'
requests = []


def run(*args, fails=False):
    result = subprocess.run(args)
    if (result.returncode != 0) != fails:
        raise RuntimeError(f'Unexpected result {result.returncode} for {args[0]}')


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        requests.append(self.path)
        if self.path == '/appcast.xml':
            data = feed.read_bytes()
            if mode == 'badfeed':
                data = data.replace(b'Fixture notes', b'Altered notes')
        elif self.path == '/' + archive.name:
            data = archive.read_bytes()
            if mode == 'altered':
                data = b'X' + data[1:]
        else:
            return self.send_error(404)
        self.send_response(200)
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data[:2048] if mode == 'interrupted' else data)


def configure(bundle, **values):
    path = bundle / 'Contents/Info.plist'
    info = plistlib.loads(path.read_bytes())
    info.update(values)
    path.write_bytes(plistlib.dumps(info))
    run('codesign', '--force', '--sign', '-', bundle)


with tempfile.TemporaryDirectory() as tmp, contextlib.ExitStack() as cleanup, ThreadingHTTPServer(('127.0.0.1', 0), Handler) as server:
    cleanup.callback(os.chdir, Path.cwd())
    os.chdir(tmp)
    url = f'http://127.0.0.1:{server.server_port}/'
    threading.Thread(target=server.serve_forever, daemon=True).start()
    cleanup.callback(server.shutdown)
    Path('Tools').mkdir()
    shutil.copy(root / 'Tools/update.zsh', 'Tools')
    shutil.copy(root / 'Tools/VerifyUpdate.swift', 'Tools')
    keys = cleanup.enter_context(tempfile.TemporaryDirectory())
    os.environ['CONTOUR_KEY_FILE'] = keys + '/key'
    os.environ['CONTOUR_PUBLIC_KEY'] = subprocess.check_output(
        ['swift', 'Tools/VerifyUpdate.swift', 'fixture', os.environ['CONTOUR_KEY_FILE']], text=True).strip()
    Path('.build').mkdir()
    Path('.build/Sparkle-2.11.0').symlink_to(sdk)
    run('ditto', root / app, app)
    identifier = 'local.contour.updateqa.' + uuid.uuid4().hex
    configure(app, CFBundleIdentifier=identifier, SUFeedURL='https://updates.invalid/appcast.xml',
              SUPublicEDKey=os.environ['CONTOUR_PUBLIC_KEY'])
    Path('notes.html').write_text('<p>Fixture notes</p>')
    correct_key = os.environ['CONTOUR_KEY_FILE']
    os.environ['CONTOUR_KEY_FILE'] = keys + '/wrong-key'
    subprocess.check_output(['swift', 'Tools/VerifyUpdate.swift', 'fixture', os.environ['CONTOUR_KEY_FILE']])
    run('zsh', 'Tools/update.zsh', 'prepare', fails=True)
    if output.exists():
        raise RuntimeError('Failed signing left a release directory')
    os.environ['CONTOUR_KEY_FILE'] = correct_key
    run('zsh', 'Tools/update.zsh', 'prepare')
    run('zsh', 'Tools/update.zsh', 'stage', 'notes.html')
    preview = (output / 'unverified/appcast.xml').read_text()
    if f'https://github.com/haykding/Contour/releases/download/v{version}/' + archive.name not in preview:
        raise RuntimeError('Incorrect HTTPS preview')
    if (output / 'verified').exists():
        raise RuntimeError('Staging created verified output')
    for mode in ['interrupted', 'altered', 'valid']:
        run('zsh', 'Tools/update.zsh', 'fixture', 'notes.html', url, fails=mode != 'valid')
        if feed.exists() != (mode == 'valid'):
            raise RuntimeError('Feed publication gate failed')
    if b'Fixture notes' not in feed.read_bytes():
        raise RuntimeError('Missing embedded release notes')
    Path('altered.zip').write_bytes(archive.read_bytes() + b'X')
    run(sdk / 'bin/sign_update', '--ed-key-file', os.environ['CONTOUR_KEY_FILE'],
        '--verify', 'altered.zip', Path(str(archive)+'.sig').read_text().strip(), fails=True)
    host = Path('Old/Contour.app')
    run('ditto', app, host)
    binary = host / 'Contents/MacOS/Contour'
    binary.unlink()
    run('swiftc', '-parse-as-library', '-F', sdk, '-framework', 'Sparkle', '-Xlinker', '-rpath',
        '-Xlinker', '@executable_path/../Frameworks', root / 'Updates.swift', root / 'Tools/UpdateProbe.swift', '-o', binary)
    configure(host, CFBundleVersion='6', CFBundleShortVersionString='1.4.0', SUFeedURL=url+'appcast.xml')
    a = dict(name='Test A', bands=[], auto=True, trim=0)
    b = dict(a, name='Test B', auto=False, trim=-3)
    settings = dict(working=b, saved=[a, b], usingB=True, otherSlot=dict(profile=a, previous=b),
                    outputPresets={'test-device':dict(device='Test DAC', profile=b)})
    seeded = {k:json.dumps(v).encode() for k,v in settings.items()}
    Path('settings.plist').write_bytes(plistlib.dumps(seeded))
    cleanup.callback(run, 'defaults', 'delete', identifier)
    run('defaults', 'import', identifier, 'settings.plist')
    run(binary, 'controls')
    for mode in ['badfeed', 'valid', 'offline', 'interrupted', 'altered', 'install']:
        if mode == 'offline':
            with ThreadingHTTPServer(('127.0.0.1', 0), Handler) as unused:
                offline = f'http://127.0.0.1:{unused.server_port}/appcast.xml'
            configure(host, SUFeedURL=offline)
        requests.clear()
        run(binary, {'valid':build, 'badfeed':'1000', 'altered':'4005', 'install':'install'}.get(mode, '2001'))
        if mode in ('interrupted', 'altered', 'install') and '/' + archive.name not in requests:
            raise RuntimeError(f'{mode} did not reach the ZIP download')
        if mode == 'offline':
            configure(host, SUFeedURL=url+'appcast.xml')
        if mode != 'install':
            run('codesign', '--verify', '--deep', '--strict', host)
    for _ in range(100):
        if binary.exists() and binary.read_bytes() == (app / 'Contents/MacOS/Contour').read_bytes():
            break
        time.sleep(0.1)
    else:
        raise RuntimeError('Install did not complete')
    run(binary, '--test')
    run('codesign', '--verify', '--deep', '--strict', host)
    restored = plistlib.loads(subprocess.check_output(['defaults', 'export', identifier, '-']))
    if any(restored.get(k) != v for k, v in seeded.items()):
        raise RuntimeError('Settings changed during upgrade')
    print('PASS: private feed, failed transfers, signatures, retry and intact bundles.')
