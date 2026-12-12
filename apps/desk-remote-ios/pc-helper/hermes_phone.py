"""Optional Hermes Gateway bridge for paired phones. No extra network listener."""
import asyncio
import base64
from contextlib import closing
import datetime as dt
import hashlib
import http.client
import json
import os
from pathlib import Path
import re
import sqlite3
import subprocess
import sys
import threading
import time
import uuid


EFFORTS = {'關閉':'none', '低':'low', '中':'medium', '高':'high', '最高':'max'}


def photos_from(data):
    if 'image' in data and 'images' in data:
        raise ValueError()
    if 'image' not in data and 'images' not in data:
        return []
    values = [data['image']] if 'image' in data else data['images']
    if not isinstance(values,list) or not 1 <= len(values) <= 4:
        raise ValueError()
    photos = []
    for encoded in values:
        if not isinstance(encoded,str) or len(encoded)>8*1024*1024:
            raise ValueError()
        raw = base64.b64decode(encoded,validate=True)
        if not (raw.startswith(b'\xff\xd8\xff') and raw.endswith(b'\xff\xd9')
                or raw.startswith(b'\x89PNG\r\n\x1a\n') and raw[-8:-4]==b'IEND'):
            raise ValueError()
        photos.append(raw)
    return photos


# Only image markup from replies, never arbitrary links, paths or tool output.
# Keep network reads separate from the paired HTTP client and its credentials.
_REMOTE = re.compile(
    r'!\[(?P<caption>[^\]\n]{0,500})\]\([ \t]*<?(?P<url>https://(?:[^\s<>()]|\([^()\s]*\))+)>?'
    r'(?:[ \t]+"[^"\n]*")?[ \t]*\)', re.I)
_IMAGE_HOSTS = frozenset({
    'commons.wikimedia.org', 'upload.wikimedia.org', 'thumb.wikimedia.org',
    'images.unsplash.com', 'images.pexels.com', 'cdn.pixabay.com', 'i.imgur.com',
    'live.staticflickr.com',
})
_MAX_DOWNLOAD = 12 * 1024 * 1024


def remote_parts(url):
    from urllib.parse import urlsplit
    if len(url) > 4096 or any(ord(c) <= 32 for c in url) or '\\' in url:
        return None
    try:
        p = urlsplit(url)
        if (p.scheme != 'https' or p.hostname not in _IMAGE_HOSTS or p.username is not None
                or p.port not in (443,None) or not p.path.startswith('/') or p.path.startswith('//')):
            return None
        if p.hostname == 'commons.wikimedia.org':
            # Special:FilePath uses this intermediary before the thumbnail CDN.
            redirect = p.path == '/w/index.php' and p.query.lower().startswith('title=special:redirect/file/')
            if not redirect and not p.path.lower().startswith(('/wiki/special:filepath/', '/wiki/special:redirect/file/')):
                return None
        return p
    except ValueError:
        return None


def photo_links(text):
    urls = []
    for match in _REMOTE.finditer(text):
        url = match['url']
        if url not in urls and remote_parts(url):
            urls.append(url)
        if len(urls) == 6:
            break
    return urls


def download_photo(url):
    import io
    import ipaddress
    import socket
    from urllib.parse import quote, urljoin
    from PIL import Image, ImageOps

    end = time.monotonic()+25
    for _ in range(5):
        p = remote_parts(url)
        if p is None:
            return None
        # Pin the public address checked on this hop. TLS still verifies the original name.
        ips = socket.getaddrinfo(p.hostname,443,socket.AF_INET,socket.SOCK_STREAM)
        ip = ipaddress.ip_address(ips[0][4][0])
        if not ip.is_global or ip.is_multicast:
            return None
        timeout = min(9,end-time.monotonic())
        if timeout <= 0:
            return None
        client = http.client.HTTPSConnection(p.hostname,timeout=timeout)
        client._create_connection = lambda addr, timeout, source_address: socket.create_connection(
            (str(ip),443),timeout,source_address)
        try:
            path = p.path
            query = p.query
            if p.hostname=='commons.wikimedia.org' and not query:
                query = 'width=1280'
            target = quote(path,safe="/:%@!$&'()*+,;=-._~")
            if query:
                target += '?' + quote(query,safe="/?%:@!$&'()*+,;=-._~")
            client.request('GET',target,headers={
                'User-Agent':'DeskRemote/0.8 (https://github.com/chunyen627-afk/mobile-apps; image preview)',
                'Accept':'image/jpeg,image/png,image/webp,image/gif'})
            reply = client.getresponse()
            if reply.status in (301,302,303,307,308) and reply.getheader('Location'):
                url = urljoin(url,reply.getheader('Location'))
                continue
            if (reply.status != 200 or reply.headers.get_content_type() not in
                    ('image/jpeg','image/png','image/webp','image/gif')
                    or int(reply.getheader('Content-Length','0'))>_MAX_DOWNLOAD):
                return None
            raw = bytearray()
            while len(raw)<=_MAX_DOWNLOAD and time.monotonic()<end:
                chunk = reply.read1(65536)
                if not chunk:
                    break
                raw.extend(chunk)
            else:
                return None
        finally:
            client.close()
        with Image.open(io.BytesIO(raw),formats=('JPEG','PNG','WEBP','GIF')) as im:
            if im.width*im.height>32000000:
                return None
            im.thumbnail((1600,1600))
            preview=ImageOps.exif_transpose(im)
            out = io.BytesIO()
            if 'A' in preview.getbands() or 'transparency' in preview.info:
                preview.convert('RGBA').save(out,'PNG')
            else:
                preview.convert('RGB').save(out,'JPEG',quality=88)
            return out.getvalue() if out.tell() <= 6*1024*1024 else None


def preview_id(chat,seq,url):
    return hashlib.sha256(json.dumps([chat,seq,url]).encode()).hexdigest()[:32]


def now():
    return dt.datetime.now(dt.timezone.utc).isoformat(timespec='seconds').replace('+00:00', 'Z')


def fail(status, message):
    return status, {'ok': False, 'error': 'hermes', 'message': message}


def read(path):
    return json.loads(Path(path).read_bytes())


def interpreter(home):
    # Use the installed environment selected by Hermes, not the helper's Python.
    candidates = sorted((home / 'installs').glob('*/facts.json'),
                        key=lambda p: p.stat().st_mtime, reverse=True)
    for path in candidates:
        env = Path(read(path)['packages']['venv']['environment'])
        exe = (env / 'Scripts/python.exe').resolve()
        if exe.is_relative_to((home / 'installs').resolve()) and exe.is_file():
            return exe
    raise FileNotFoundError('Hermes environment')


MODES = {'daily': '日常', 'light': '小型遊戲', 'game': '大型遊戲／設計',
         'ai35': 'AI 專用', 'mining': '挖礦專用', 'quiet': '省電靜音',
         'protected': '保護模式', 'stop': '全部停止'}


def panel_state(cfg):
    if not cfg.get('console'):
        return {}
    try:
        state = read(Path(cfg['console']) / 'console-state.json')
        if state.get('closed') or not -2 <= time.time()-float(state.get('updated', 0)) <= 10:
            return {}
        return state
    except (OSError, ValueError, AttributeError, TypeError):
        return {}


def probe(cfg, panel):
    # Windows may take ~2 seconds to report a refused local TCP connection.
    client = http.client.HTTPConnection('127.0.0.1', cfg['port'], timeout=3.5)
    try:
        client.request('GET', '/v1/status')
        reply = client.getresponse()
        state = json.loads(reply.read(65536))
        if reply.status != 200 or state.get('model') != cfg['model']:
            return 'unknown', False
        if state.get('loaded') is True:
            return ('working' if (state.get('activity') or {}).get('in_flight') else 'loaded'), True
        if state.get('loading'):
            return 'loading', False
        if state.get('loaded') is False and (state.get('auto_load') or panel.get('released')):
            return 'standby', True
        return ('unloaded' if state.get('loaded') is False else 'unknown'), False
    except ConnectionRefusedError:
        if panel.get('busy') and panel.get('owned_pids'):
            return 'loading', False
        return ('unknown' if panel.get('owned_pids') else 'off'), False
    except (OSError, ValueError, AttributeError, http.client.HTTPException):
        return 'unknown', False
    finally:
        client.close()


def model_online(cfg):
    return probe(cfg, panel_state(cfg))[1]


def console_summary(cfg, panel):
    phase, ready = probe(cfg, panel)
    mode = panel.get('mode')
    detail = panel.get('detail') or ''
    def field(pattern):
        match = re.search(pattern, detail)
        return match[1] if match else None
    return dict(mode=MODES.get(mode,'控制台未連線'), phase=phase, ready=ready,
                busy=bool(panel.get('busy') or panel.get('pending_login')),
                mining=field(r'挖礦：([^｜\n]{1,45})'), tps=field(r'35B：([^\n]{1,52})'),
                memory=field(r'可用記憶體 ([0-9.]+ GiB)'),
                vram=(re.search(r'（([0-9.]+%)）', panel.get('vram',''))[1]
                      if re.search(r'（([0-9.]+%)）', panel.get('vram','')) else None))


def configured(folder):
    path = folder / 'hermes-local.json'
    if not path.is_file():
        return None
    try:
        cfg = read(path)
        if cfg.get('enabled') is not True:
            return None
        if not (isinstance(cfg['port'], int) and 1024 <= cfg['port'] <= 65535
                and all(re.fullmatch(r'[A-Za-z0-9._-]{1,128}', cfg[k]) for k in ('model', 'provider'))
                and Path(cfg['cwd']).is_absolute() and Path(cfg['cwd']).is_dir()):
            raise ValueError()
        return Bridge(folder, cfg)
    except Exception:
        import logging
        logging.warning('Hermes bridge disabled: check local settings')
        return None


class Bridge:
    """Only threads created via this helper can be read, resumed or interrupted."""
    def __init__(self, folder, cfg):
        self.cfg = cfg
        self.folder = folder
        self.db = folder / 'hermes-phone.sqlite3'
        self.home = Path(os.environ.get('LOCALAPPDATA', folder)) / 'hermes'
        self.changed = threading.Condition()
        self.active = self.process = None
        self.health = (0, False)
        self.pending_load = None
        self.daily_offer = None
        self.preview_pending = {}
        self.preview_retry = {}
        self.preview_running = False
        with closing(self.connect()) as con, con:
            con.executescript("""
              CREATE TABLE IF NOT EXISTS chats(
                id TEXT PRIMARY KEY, sid TEXT UNIQUE, title TEXT, updated TEXT);
              CREATE TABLE IF NOT EXISTS phone_effort(chat TEXT PRIMARY KEY, label TEXT);
              CREATE TABLE IF NOT EXISTS phone_images(
                id TEXT PRIMARY KEY, chat TEXT NOT NULL, seq INTEGER NOT NULL, image BLOB NOT NULL);
              CREATE INDEX IF NOT EXISTS phone_images_seq ON phone_images(chat,seq);
              CREATE TABLE IF NOT EXISTS jobs(
                id TEXT PRIMARY KEY, fingerprint TEXT, kind TEXT, chat TEXT,
                state TEXT, message TEXT, admitted INTEGER DEFAULT 0);
              CREATE TABLE IF NOT EXISTS events(
                seq INTEGER PRIMARY KEY, chat TEXT, ts TEXT, kind TEXT,
                text TEXT, tool TEXT, failed INTEGER);
              CREATE INDEX IF NOT EXISTS by_chat ON events(chat,seq);
            """)
            for job in con.execute("SELECT * FROM jobs WHERE state='running'").fetchall():
                self.finish(con, job['id'], '連線中斷，請先在 Hermes 確認進度。為避免重複執行，沒有重送。', True)

    def connect(self):
        con = sqlite3.connect(self.db, timeout=3)
        con.row_factory = sqlite3.Row
        return con

    def available(self):
        if time.monotonic() > self.health[0]:
            self.health = (time.monotonic() + 5, model_online(self.cfg))
        return self.health[1]

    def summary(self):
        panel = panel_state(self.cfg)
        summary = console_summary(self.cfg, panel)
        # Older phone builds must never interpret a daily change as a load-only action.
        summary['canLoad'] = False
        running = panel.get('miner_running')
        mode = panel.get('mode')
        with self.changed:
            if self.pending_load:
                request, stamp = self.pending_load
                if panel.get('last_request') == request:
                    if panel.get('error'):
                        summary['issue'] = '切回日常失敗，請查看電腦上的控制台紀錄。'
                    elif not summary['busy'] and mode == 'daily' and summary['ready']:
                        self.pending_load = None
                elif time.monotonic()-stamp < 12:
                    summary['busy'] = True
                else:
                    summary['issue'] = '控制台尚未回應，請檢查電腦連線。'
            if (panel.get('phone_daily') is True and panel.get('prepared')
                    and mode in MODES and mode not in ('daily','protected')
                    and type(running) is bool and not summary['busy'] and not self.active
                    and summary['phase'] in ('off','standby','unloaded','loaded')):
                key = (panel.get('pid'), mode, running)
                if (not self.daily_offer or self.daily_offer[0]!=key
                        or self.daily_offer[1] < time.monotonic()):
                    self.daily_offer = (key, time.monotonic()+60, uuid.uuid4().hex)
                summary.update(dailyConfirmation=self.daily_offer[2], minerRunning=running)
            else:
                self.daily_offer = None
        return summary

    def return_daily(self, body):
        if (not isinstance(body,dict) or set(body) != {'confirmation','startMining'}
                or type(body['startMining']) is not bool or not isinstance(body['confirmation'],str)):
            return fail(400,'請確認切回日常及本次挖礦狀態')
        with self.changed:
            state = self.summary()
            if (not self.daily_offer or state.get('dailyConfirmation') != body['confirmation']
                    or body['startMining'] == state.get('minerRunning')):
                return fail(409,'狀態已變更或確認已過期，請重新整理後再確認。')
            pid, mode, running = self.daily_offer[0]
            self.daily_offer = None
            folder = Path(self.cfg['console'])
            ident = uuid.uuid4().hex
            target = folder/'console-request.json'
            temp = folder/('phone-'+ident+'.tmp')
            try:
                if target.exists():
                    return fail(409,'控制台正在處理其他要求')
                temp.write_text(json.dumps(dict(id=ident, action='mobile_daily', at=time.time(),
                                                pid=pid, mode=mode, start_mining=not running)),
                                encoding='utf8')
                temp.rename(target)  # Windows refuses to overwrite a concurrent request.
            except OSError:
                return fail(503,'無法送出要求，請檢查控制台')
            finally:
                temp.unlink(missing_ok=True)
            self.pending_load = (ident,time.monotonic())
            self.health = (0, False)
            msg = '正在切回日常，請留意手機上的挖礦授權通知。' if not running else '正在切回日常，保留目前挖礦。'
            return 200, dict(id=ident, app='hermes', kind='daily', state='done', message=msg)

    def decorate(self, state):
        state['console'] = self.summary()
        state['apps']['hermes'] = {'available': True, 'running': state['console']['ready']}
        state['capabilities'] = [*state['capabilities'], 'hermes', 'hermes-photos']
        state['efforts'] = dict(state.get('efforts') or {}, hermes=list(EFFORTS))
        state['stop'] = [*state.get('stop', []), 'hermes']
        return state

    def launch(self, running, start):
        # There is no caller-supplied path, process name or command line.
        exe = self.home / 'hermes-agent/apps/desktop/release/win-unpacked/Hermes.exe'
        with self.changed:
            if running('Hermes.exe'):
                message = 'Hermes 桌面版已在執行'
            elif not exe.is_file() or not start:
                return fail(404, '找不到 Hermes 桌面版，請檢查電腦上的安裝位置')
            elif time.monotonic() < getattr(self, 'launch_until', 0):
                message = 'Hermes 桌面版啟動中'
            else:
                try:
                    start(str(exe), cwd=str(exe.parent))
                except OSError:
                    return fail(503, '無法啟動 Hermes 桌面版')
                self.launch_until = time.monotonic() + 12
                message = '正在開啟 Hermes 桌面版'
        return 200, dict(id=uuid.uuid4().hex, app='hermes', kind='launch',
                         state='done', message=message)

    def sessions(self, limit):
        with closing(self.connect()) as con:
            rows = con.execute("""SELECT c.*, EXISTS(SELECT 1 FROM jobs j
                WHERE j.chat=c.id AND j.state='running') AS busy FROM chats c
                ORDER BY updated DESC, rowid DESC LIMIT ?""", (max(1, min(100, limit)),))
            chats = [dict(id=r['id'], title=r['title'], updatedAt=r['updated'], hasTranscript=True,
                          status='active' if r['busy'] else 'idle') for r in rows]
        summary = self.summary()
        warning = summary.get('issue')
        if summary['mode']=='保護模式':
            warning = '上次異常關機。請先在電腦確認狀態，手機不會解除保護。'
        elif not summary['ready'] and not summary.get('dailyConfirmation') and not summary['busy'] and not warning:
            warning = '35B 尚未就緒。仍可查看先前對話，請確認電腦端控制台。'
        return 200, dict(ok=True, app='hermes', sessions=chats, warning=warning, console=summary)

    def page(self, chat, after, epoch, wait):
        deadline = time.monotonic() + min(max(wait, 0), 15)
        with self.changed, closing(self.connect()) as con:
            if not con.execute('SELECT 1 FROM chats WHERE id=?', (chat,)).fetchone():
                return fail(404, '找不到這個手機對話')
            while True:
                busy = con.execute("SELECT 1 FROM jobs WHERE chat=? AND state='running'", (chat,)).fetchone()
                # Include new attachments in the epoch so a phone with the original
                # caption-only message replaces its cached copy on the next poll.
                revision = con.execute('SELECT max(rowid) FROM phone_images WHERE chat=?',(chat,)).fetchone()[0]
                version = chat + ('-run' if busy else '-idle') + '-p' + str(revision or 0)
                reset = version != epoch
                rows = con.execute('SELECT * FROM events WHERE chat=? AND seq>? ORDER BY seq DESC LIMIT 301',
                                   (chat, 0 if reset else max(0, after))).fetchall()
                left = deadline - time.monotonic()
                if reset or rows or left <= 0:
                    break
                self.changed.wait(left)
            events = [dict(seq=r['seq'], ts=r['ts'], kind=r['kind'], text=r['text'],
                           tool=r['tool'], isError=bool(r['failed'])) for r in reversed(rows[:300])]
            meta = con.execute('SELECT label FROM phone_effort WHERE chat=?',(chat,)).fetchone()
            if events:
                by_seq = {e['seq']:e for e in events}
                for seq, ident in con.execute('SELECT seq,id FROM phone_images WHERE chat=? AND seq>=? AND seq<=? ORDER BY rowid',
                                                (chat,events[0]['seq'],events[-1]['seq'])):
                    if seq in by_seq:
                        by_seq[seq].setdefault('images',[]).append(ident)
            for event in reversed(events):
                if event['kind'] != 'assistant' or '![' not in event['text']:
                    continue
                links = photo_links(event['text'])
                ids = event.get('images',[])
                order = []
                for url in links:
                    ident = preview_id(chat,event['seq'],url)
                    order.append(ident)
                    if ident not in ids:
                        self.queue_preview(ident,chat,event['seq'],url)
                if ids:
                    event['images'] = [i for i in order if i in ids] + [i for i in ids if i not in order]
                # The installed app draws attachments and can open ordinary Markdown links.
                # Keep the source usable if a host declines or cannot serve a preview.
                event['text'] = _REMOTE.sub(lambda m: '['+(m['caption'] or '開啟原圖')+']('+m['url']+')',event['text'])
            return 200, dict(ok=True, epoch=version, reset=reset or len(rows)>300, earlier=len(rows)>300,
                             meta=dict(effort=meta[0] if meta else None),
                             events=events, cursor=events[-1]['seq'] if events else after,
                             status='working' if busy else 'idle')

    def queue_preview(self, ident, chat, seq, url):
        # Called with self.changed held. A slow image never delays the message.
        if (ident in self.preview_pending or len(self.preview_pending)>=12
                or self.preview_retry.get(ident,0)>time.monotonic()):
            return
        self.preview_pending[ident]=(chat,seq,url)
        if not self.preview_running:
            self.preview_running=True
            threading.Thread(target=self.fetch_previews,daemon=True).start()

    def fetch_previews(self):
        while True:
            with self.changed:
                if not self.preview_pending:
                    self.preview_running=False
                    return
                ident=next(iter(self.preview_pending))
                chat,seq,url=self.preview_pending[ident]
            ok=False
            try:
                raw=download_photo(url)
                if raw:
                    with self.changed, closing(self.connect()) as con, con:
                        con.execute("""INSERT OR IGNORE INTO phone_images(id,chat,seq,image)
                                       SELECT ?,chat,seq,? FROM events
                                       WHERE chat=? AND seq=? AND kind='assistant' AND instr(text,?)>0""",
                                    (ident,raw,chat,seq,url))
                    ok=True
            except Exception:
                # No raw URL, signed query, or message content in logs.
                pass
            with self.changed:
                self.preview_pending.pop(ident,None)
                if not ok:
                    if len(self.preview_retry)>=256:
                        self.preview_retry.pop(next(iter(self.preview_retry)))
                    self.preview_retry[ident]=time.monotonic()+900
                self.changed.notify_all()
            time.sleep(1)

    def picture(self, chat, ident):
        with closing(self.connect()) as con:
            row = con.execute('SELECT image FROM phone_images WHERE chat=? AND id=?',(chat,ident)).fetchone()
            return row[0] if row else None

    def accepted(self, con, chat, text, photos, effort):
        self.event(con,chat,'user',text)
        seq = con.execute('SELECT last_insert_rowid()').fetchone()[0]
        for photo in photos:
            con.execute('INSERT INTO phone_images VALUES(?,?,?,?)',(uuid.uuid4().hex,chat,seq,photo))
        if effort:
            con.execute('INSERT OR REPLACE INTO phone_effort VALUES(?,?)',(chat,effort))

    def status(self, ident, con=None):
        if con is None:
            with closing(self.connect()) as db:
                return self.status(ident, db)
        job = con.execute('SELECT j.*,c.title FROM jobs j LEFT JOIN chats c ON j.chat=c.id WHERE j.id=?',
                          (ident,)).fetchone()
        if not job:
            return fail(404, '找不到手機任務')
        state = 'done' if job['admitted'] else job['state']
        return 200, dict(id=ident, app='hermes', state=state, kind=job['kind'], sessionId=job['chat'],
                         title=job['title'], message=job['message'], verified=bool(job['admitted']))

    def event(self, con, chat, kind, text, tool=None, failed=False):
        con.execute('INSERT INTO events(chat,ts,kind,text,tool,failed) VALUES(?,?,?,?,?,?)',
                    (chat, now(), kind, text[:64000], tool, failed))
        con.execute('UPDATE chats SET updated=? WHERE id=?', (now(), chat))

    def finish(self, con, ident, text, failed):
        job = con.execute('SELECT * FROM jobs WHERE id=?', (ident,)).fetchone()
        if job and job['state']=='running':
            if job['admitted']:
                self.event(con, job['chat'], 'status' if failed else 'assistant', text, failed=failed)
            con.execute('UPDATE jobs SET state=?,message=? WHERE id=?',
                        ('failed' if failed else 'done', text[:200] if failed else '已送出', ident))

    def post(self, parts, data):
        if parts == ['daily']:
            return self.return_daily(data)
        if parts == ['sessions']:
            kind, chat = 'new', None
        elif len(parts)==3 and parts[0]=='sessions' and parts[2] in ('messages','stop'):
            kind, chat = ('send' if parts[2]=='messages' else 'stop'), parts[1]
        else:
            return fail(404, '不支援此操作')
        if kind == 'stop':
            with self.changed:
                if not self.active or self.active[1] != chat or not self.process:
                    return fail(409, '沒有可停止的手機任務')
                try:
                    self.process.stdin.write('stop\n')
                    self.process.stdin.flush()
                except (OSError, ValueError):
                    return fail(409, '任務已結束')
                return 200, dict(id=uuid.uuid4().hex, app='hermes', kind='stop', state='done',
                                 sessionId=chat, message='已送出停止要求，請等候 Hermes 回報。')
        if set(data)-{'text','clientMsgId','force','image','images','effort'}:
            return fail(400, 'Hermes 不支援這項參數')
        effort = data.get('effort')
        if effort is not None and (not isinstance(effort,str) or effort not in EFFORTS):
            return fail(400, '不支援的推理強度')
        try:
            photos = photos_from(data)
        except ValueError:
            return fail(400,'請選擇 1 到 4 張 JPEG 或 PNG，每張最多 6 MiB')
        text = data.get('text','')
        if photos and isinstance(text,str) and not text.strip():
            text = '請用繁體中文描述照片中的內容。'
        if not isinstance(text, str) or not text.strip() or len(text)>16000 or '\0' in text:
            return fail(400, '請輸入 1 到 16000 字')
        try:
            ident = 'hermes-' + uuid.UUID(str(data.get('clientMsgId'))).hex
            key = [kind,chat,text]
            if effort or photos:
                key.extend([effort, [hashlib.sha256(p).hexdigest() for p in photos]])
            fingerprint = hashlib.sha256(json.dumps(key).encode()).hexdigest()
        except ValueError:
            return fail(400, '訊息編號無效')
        with self.changed, closing(self.connect()) as con, con:
            old = con.execute('SELECT * FROM jobs WHERE id=?', (ident,)).fetchone()
            if old:
                if old['state']=='failed' and not old['admitted']:
                    return fail(409, '上次送出狀態不明，請先在 Hermes 確認，再重新輸入。')
                if old['fingerprint']!=fingerprint:
                    return fail(409, '請關閉輸入頁後重開，避免重複送出')
                return self.status(ident, con)
            if self.active:
                return fail(409, '35B 正在執行手機任務，請等本輪完成')
            sid = None
            if chat is not None:
                row = con.execute('SELECT sid FROM chats WHERE id=?',(chat,)).fetchone()
                if not row:
                    return fail(404, '找不到這個手機對話')
                sid = row[0]
            if not self.available():
                return fail(503, '本機 35B 尚未就緒，請先在 AI 控制台載入')
            chat = chat or uuid.uuid4().hex
            con.execute('INSERT INTO jobs VALUES(?,?,?,?,?,?,0)',
                        (ident,fingerprint,kind,chat,'running','正在連線到 Hermes…'))
            con.commit()
            self.active = (ident,chat)
            threading.Thread(target=self.run, args=(ident,chat,sid,text.strip(),photos,effort), daemon=True).start()
            return self.status(ident, con)

    def run(self, ident, chat, sid, text, photos, effort):
        reason = '無法確認執行結果，請查看電腦上的 Hermes。'
        try:
            exe = interpreter(self.home)
            env = dict(os.environ, HERMES_HOME=str(self.home), PYTHONUTF8='1')
            env.pop('HERMES_TUI_GATEWAY_URL',None)
            with subprocess.Popen([str(exe), '-I', '-X', 'utf8', str(Path(__file__).resolve())],
                    stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                    encoding='utf8', env=env, cwd=self.cfg['cwd'],
                    creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0)) as proc:
                proc.stdin.write(json.dumps(dict(cfg=self.cfg, sid=sid, text=text, request=ident,
                                                 effort=effort, images=[base64.b64encode(p).decode('ascii') for p in photos]))+'\n')
                proc.stdin.flush()
                with self.changed:
                    self.process = proc
                for line in proc.stdout:
                    if not line.startswith('HERMES_PHONE:'):
                        continue
                    msg = json.loads(line.split(':',1)[1])
                    with self.changed, closing(self.connect()) as con, con:
                        if msg['type']=='accepted':
                            if sid and sid!=msg['sid']:
                                raise RuntimeError('session mismatch')
                            if not sid:
                                title = '手機 · '+' '.join(text.split())[:36]
                                con.execute('INSERT INTO chats VALUES(?,?,?,?)',(chat,msg['sid'],title,now()))
                            self.accepted(con,chat,text,photos,msg.get('effort'))
                            con.execute("UPDATE jobs SET admitted=1,message='Hermes 已收到' WHERE id=?", (ident,))
                        elif msg['type']=='tool':
                            self.event(con, chat, msg['kind'], msg['text'], msg['tool'], msg['failed'])
                        elif msg['type']=='result':
                            self.finish(con,ident,msg['text'],msg['failed'])
                        self.changed.notify_all()
        except Exception:
            reason = '無法連線到 Hermes，請在電腦確認安裝及本機 35B 設定。'
        finally:
            with self.changed, closing(self.connect()) as con, con:
                self.finish(con,ident,reason,True)
                self.active = self.process = None
                self.changed.notify_all()


def emit(event_type, **values):
    print('HERMES_PHONE:'+json.dumps(dict(type=event_type,**values)),flush=True)


def problem(text):
    emit('result',text=text,failed=True)


async def worker():
    """Runs under Hermes' own interpreter, with messages on private pipes only."""
    data = json.loads(sys.stdin.readline())
    cfg, sid = data['cfg'], data['sid']
    home = Path(os.environ['HERMES_HOME'])
    sys.path.insert(0,str(home/'hermes-agent'))
    import hermes_yaml as yaml
    from hermes_cli.gateway_client import connect_gateway
    from hermes_cli.gateway_chat_view import GatewayChatView
    settings = yaml.safe_load((home/'config.yaml').read_bytes())
    model = settings['model']
    provider = settings['providers'][cfg['provider']]
    url = 'http://127.0.0.1:%d/v1' % cfg['port']
    if (model.get('provider') != cfg['provider'] or model.get('default') != cfg['model']
        or any((record.get('base_url') or '').rstrip('/')!=url for record in (model,provider))
        or not model_online(cfg)):
        return problem('Hermes 預設並非指定的本機 35B，已取消送出。')

    class Output:
        def on_tool_progress(self, event, tool, *args, **kw):
            start = event=='tool.started'
            failed = bool(kw.get('is_error'))
            name = str(tool or 'tool')[:80]
            emit('tool',kind='tool_call' if start else 'tool_result',tool=name,failed=failed,
                 text=('執行 '+name if start else '工具回報錯誤' if failed else '執行完成'))

        def on_text_delta(self, text):
            pass  # Only committed responses go to the phone.

        def emit_result(self, result, **kw):
            text = result.get('final_response') or ''
            if result.get('interrupted'):
                problem('本次任務已停止。')
            elif result.get('failed') or kw.get('exit_code') or not text.strip():
                problem('本輪未完成，請到 Hermes 桌面版查看是否有權限、確認問題或模型錯誤。')
            else:
                emit('result',text=text,failed=False)
            return kw.get('exit_code',0)

    async with connect_gateway() as client:
        snap = (await client.rpc('session.resume',session_id=sid) if sid else
                await client.rpc('session.create',request_id=data['request'],source='gui',
                                 cwd=cfg['cwd'],title='手機 · '+' '.join(data['text'].split())[:36]))
        info = snap.get('info') or {}
        if (info.get('provider')!=cfg['provider'] or info.get('model')!=cfg['model']
                or (sid and sid!=snap.get('stored_session_id'))):
            return problem('這個對話未使用指定的本機模型，已取消送出。')
        if snap.get('running') or snap.get('prompts') or snap.get('pending'):
            return problem('此對話還在執行或等待確認，請先到 Hermes 桌面版查看。')

        session = sid or snap.get('stored_session_id') or snap.get('session_id')
        if not session:
            return problem('無法核對 Hermes 對話。')
        effort = data.get('effort')
        if effort:
            try:
                await client.rpc('session.mutate',session_id=session,request_id=uuid.uuid4().hex,
                                 expected_revision=snap['revision'],expected_generation=snap['execution_generation'],
                                 operation='reasoning',payload={'effort':EFFORTS[effort]})
                snap = await client.rpc('session.resume',session_id=session)
                info = snap.get('info') or {}
                if (info.get('provider')!=cfg['provider'] or info.get('model')!=cfg['model']
                        or snap.get('stored_session_id')!=session
                        or info.get('reasoning_effort')!=EFFORTS[effort]):
                    return problem('無法核對這個對話的推理強度，未送出。')
            except Exception:
                return problem('Hermes 未能切換推理強度，請重新整理再試。')
        effort = next((k for k,v in EFFORTS.items() if v==info.get('reasoning_effort')),None)
        attachments = []
        try:
            for encoded in data.get('images',[]):
                staged = await client.rpc('image.attach_bytes',session_id=session,content_base64=encoded)
                attachments.append({'path':staged['path'],'mime':staged['mime']})
        except Exception:
            return problem('Hermes 無法接收照片，請縮小照片後再試。')

        class PhoneClient:
            def __getattr__(self, name):
                return getattr(client,name)

            async def rpc(self, method, **kw):
                if method=='prompt.submit' and attachments and kw.get('session_id')==session:
                    kw['attachments'] = attachments
                return await client.rpc(method,**kw)

        class MobileView(GatewayChatView):
            async def submit(self, text):
                receipt = await super().submit(text)
                if (receipt or {}).get('admission_id'):
                    emit('accepted',sid=self.session_id,effort=effort)
                return receipt

        view = MobileView(PhoneClient(),snap,quiet=True,emitter=Output(),resumed=bool(sid))
        view.unattended = False
        loop = asyncio.get_running_loop()
        stop = asyncio.Event()
        def listen():
            if os.read(sys.stdin.fileno(),16).strip()==b'stop':
                loop.call_soon_threadsafe(stop.set)
        threading.Thread(target=listen,daemon=True).start()
        async def interrupt():
            await stop.wait()
            if getattr(view,'finite_admission',None) and view.finite_admission not in view.completions:
                await view.command('/stop')
        task=asyncio.create_task(interrupt())
        try:
            await view.run(data['text'],oneshot=True)
        finally:
            task.cancel()


class DemoBridge(Bridge):
    """Isolated simulator fixtures, enabled only by the fake desktop helper."""
    def summary(self):
        if not getattr(self,'demo_daily',False):
            return dict(mode='小型遊戲',phase='off',ready=False,busy=False,canLoad=False,
                        minerRunning=True,dailyConfirmation='demo')
        return dict(mode='日常',phase='loaded',ready=True,busy=False,canLoad=False)

    def return_daily(self, body):
        if body != dict(confirmation='demo',startMining=False):
            return fail(409,'示範要求無效')
        self.demo_daily = True
        return 200, dict(id='demo',app='hermes',kind='daily',state='done',message='已切回日常')

    def available(self):
        return True

    def launch(self, running, start):
        return 200, dict(id='demo', app='hermes', kind='launch', state='done', message='Hermes 示範桌面已開啟')

    def run(self, ident, chat, sid, text, photos, effort):
        with self.changed, closing(self.connect()) as con, con:
            if not sid:
                con.execute('INSERT INTO chats VALUES(?,?,?,?)',(chat,chat,text[:36],now()))
            self.accepted(con,chat,text,photos,effort)
            con.execute("UPDATE jobs SET admitted=1 WHERE id=?", (ident,))
            self.finish(con,ident,f'Hermes demo: {text} / {effort} / {len(photos)}',False)
            self.active = None
            self.changed.notify_all()


if __name__=='__main__':
    try:
        asyncio.run(worker())
    except Exception:
        problem('Hermes Gateway 無法完成請求，請先在電腦確認服務與對話狀態。')
