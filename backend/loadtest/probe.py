"""Direct checks used by ci.sh: slow transfers, single timings and simultaneous requests."""
import json, os, statistics, subprocess, sys, threading, time, urllib.error, urllib.request, uuid

MODE, BASE = sys.argv[1], sys.argv[2]
M = json.load(open(sys.argv[3])); F = json.load(open(sys.argv[4]))
TEACHER = M['teacher']['token']; STUDENTS = [s['token'] for s in M['students']]


def call(method, path, token=None, data=None, files=None, timeout=30):
    """Returns (status, seconds, body). Status 0 is no answer."""
    headers = {'Accept': 'application/json'}
    if token: headers['Authorization'] = 'Bearer ' + token
    body = None
    if files:
        mark = uuid.uuid4().hex
        parts = [f'--{mark}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'.encode() for k, v in (data or {}).items()]
        for k, (name, kind, content) in files.items():
            parts.append(f'--{mark}\r\nContent-Disposition: form-data; name="{k}"; filename="{name}"\r\nContent-Type: {kind}\r\n\r\n'.encode() + content + b'\r\n')
        body = b''.join(parts) + f'--{mark}--\r\n'.encode()
        headers['Content-Type'] = 'multipart/form-data; boundary=' + mark
    elif data is not None:
        body = json.dumps(data).encode(); headers['Content-Type'] = 'application/json'
    url = path if path.startswith('http') else BASE + '/api/v1' + path
    start = time.time()
    try:
        with urllib.request.urlopen(urllib.request.Request(url, body, headers, method=method), timeout=timeout) as r:
            return r.status, time.time() - start, r.read()
    except urllib.error.HTTPError as e:
        return e.code, time.time() - start, e.read()
    except Exception as e:
        return 0, time.time() - start, repr(e).encode()


def together(requests):
    """Fires every request at the same instant."""
    gate = threading.Barrier(len(requests)); out = [None] * len(requests)
    def run(i, r):
        gate.wait(); out[i] = call(*r[0], **r[1])
    threads = [threading.Thread(target=run, args=(i, r)) for i, r in enumerate(requests)]
    [t.start() for t in threads]; [t.join() for t in threads]
    return out


def sql(query):
    return subprocess.run(['docker', 'exec', 'pg', 'psql', '-tAqU', 'postgres', '-d', 'pindo', '-c', query], capture_output=True, text=True).stdout.strip()


def alive(label, seconds=15):
    """Asks for a light page twice a second and tells how long people wait."""
    times, dead, end = [], 0, time.time() + seconds
    while time.time() < end:
        status, took, _ = call('GET', '/ping', timeout=5)
        if status == 200: times.append(took * 1000)
        else: dead += 1
        time.sleep(max(0, 0.5 - took))
    print(f'{label}: answered {len(times)}, no answer in 5 s: {dead}' + (f', median {statistics.median(times):.0f} ms, slowest {max(times):.0f} ms' if times else ''))


def slow(commands, label):
    procs = [subprocess.Popen(c, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) for c in commands]
    time.sleep(3)
    alive(label)
    running = sum(p.poll() is None for p in procs)
    [p.kill() for p in procs]; [p.wait() for p in procs]
    print(f'transfers still running at the end: {running} of {len(procs)}')
    time.sleep(6)


if MODE == 'single':
    s = STUDENTS[0]; storm = M['storm_cohort_id']
    for name, args in {
        'student dashboard': ('GET', '/student/dashboard', s),
        'notifications': ('GET', '/notifications', s),
        'my chats': ('GET', '/cohorts/chats', s),
        'chat of a 320-student cohort': ('GET', f'/cohorts/{storm}/chat/messages', s),
        'library': ('GET', f'/student/cohorts/{storm}/library', s),
        'my payments': ('GET', '/student/orders', s),
        'search y': ('GET', '/search?q=y', s),
        'cohort explorer': ('GET', '/student/cohorts', s),
        'class entry': ('POST', f"/sessions/{M['storm_session_id']}/token", s),
        'teacher dashboard': ('GET', '/teacher/dashboard', TEACHER),
        'teacher cohort list': ('GET', '/teacher/cohorts', TEACHER),
        'teacher cohort page': ('GET', f'/teacher/cohorts/{storm}', TEACHER),
        'teacher recordings': ('GET', '/teacher/recordings', TEACHER),
        'teacher public page': ('GET', f"/teachers/{F['teacher_code']}/showcase", s),
        'parent academics': ('GET', f"/parent/children/{M['parents'][0]['child_id']}/academics", M['parents'][0]['token']),
        'exam bank': ('GET', '/exams', s),
    }.items():
        runs = [call(*args) for _ in range(6)]
        took = sorted(r[1] * 1000 for r in runs[1:])
        print(f'{name:32} first {runs[0][1] * 1000:6.0f}  then {took[2]:6.0f} ms  {len(runs[-1][2]) / 1024:7.1f} KB  status {runs[-1][0]}')

elif MODE == 'downloads':
    alive('before', 5)
    slow([['curl', '-s', '-o', '/dev/null', '--limit-rate', '250k', F['stream_url']]] * 16, 'during 16 downloads')
    alive('after', 5)

elif MODE == 'uploads':
    init = json.loads(call('POST', '/teacher/recordings/uploads/init', TEACHER, {
        'title': 'slow', 'filename': 'a.mp4', 'total_size_bytes': 16 * 8388608, 'total_chunks': 16, 'chunk_size_bytes': 8388608})[2])
    with open('/tmp/chunk.bin', 'wb') as f: f.write(os.urandom(8388608))
    slow([['curl', '-s', '--limit-rate', '250k', '-H', 'Authorization: Bearer ' + TEACHER, '-F', f'chunk_index={i}', '-F', 'chunk_file=@/tmp/chunk.bin',
           f"{BASE}/api/v1/teacher/recordings/uploads/{init['upload_id']}/chunk"] for i in range(16)], 'during 16 uploads')

elif MODE == 'races':
    def show(name, answers, invariant, value, expected):
        codes = {}
        for a in answers: codes[a[0]] = codes.get(a[0], 0) + 1
        ok = str(value) == str(expected) and not any(c == 0 or c >= 500 for c in codes)
        print(f"{'ok  ' if ok else 'BAD '} {name}: answers {codes}; {invariant} = {value} (expected {expected})")
        for a in answers:
            if a[0] >= 500: print('     ', a[2][:200]); break
    n = 12; one = STUDENTS[5]; me = M['students'][5]['id']

    free = F['free_cohort']
    a = together([(('POST', f"/student/cohorts/{free}/join", one, {'by_request': 1}), {})] * n)
    show('one entry request pressed 12 times', a, 'requests', sql(f"select count(*) from cohort_join_requests where cohort_id={free}"), 1)
    for t in STUDENTS[20:20 + n]: call('POST', f"/student/cohorts/{free}/join", t, {'by_request': 1})
    waiting = sql(f"select string_agg(id::text, ',') from cohort_join_requests where cohort_id={free}").split(',')
    a = together([(('POST', f"/cohort-join-requests/{i}/accept", TEACHER), {}) for i in waiting])
    show('last seat of a cohort, 13 requests accepted at once', a, 'members', sql(f"select count(*) from cohort_members where cohort_id={F['free_cohort']}"), 1)

    pdf = b'%PDF-1.4\n' + os.urandom(2000)
    a = together([(('POST', f"/student/cohorts/{F['paid_cohort']}/subscribe-receipt", one, {'payment_method': 'BaridiMob'}, {'receipt': ('r.pdf', 'application/pdf', pdf)}), {})] * n)
    show('one receipt pressed 12 times', a, 'orders', sql(f"select count(*) from orders where user_id={me} and cohort_id={F['paid_cohort']}"), 1)
    left = subprocess.run(['docker', 'exec', 'pindo', 'sh', '-c', 'find storage/app/public/receipts -type f | wc -l'], capture_output=True, text=True).stdout.strip()
    print(f'      receipt files kept on the disk: {left}')

    a = together([(('POST', '/teacher/payouts/request', TEACHER, {'amount': 8000, 'ccp_account': '12345678'}), {})] * n)
    show('one withdrawal pressed 12 times', a, 'paid out over balance', sql(f"select count(*) from teacher_payouts where teacher_id={F['teacher_id']}"), 1)

    mail = f'race{uuid.uuid4().hex[:8]}@loadtest.local'
    a = together([(('POST', '/auth/register', None, {'name': 'R', 'email': mail, 'password': 'LoadTest#2026!', 'password_confirmation': 'LoadTest#2026!', 'role': 'student'}), {})] * n)
    show('one registration pressed 12 times', a, 'accounts', sql(f"select count(*) from users where email='{mail}'"), 1)

    device = 'device-' + uuid.uuid4().hex
    a = together([(('POST', '/devices', one, {'token': device, 'platform': 'android'}), {})] * n)
    show('one phone registered 12 times', a, 'devices', sql(f"select count(*) from device_tokens where token='{device}'"), 1)

    if F['exam']:
        a = together([(('POST', f"/exams/{F['exam']}/simulations/start", one, {}), {})] * n)
        show('one exam started 12 times', a, 'open simulations', sql(f"select count(*) from exam_simulations where user_id={me} and status='in_progress'"), 1)

    a = together([(('POST', f"/cohorts/{M['storm_cohort_id']}/chat/messages/{F['message']}/read", one, {}), {})] * n)
    show('one message read 12 times', a, 'read marks', sql(f"select count(*) from cohort_message_reads where message_id={F['message']} and user_id={me}"), 1)

    a = together([(('POST', f"/cohorts/{M['storm_cohort_id']}/chat/messages/{F['message']}/react", STUDENTS[40 + i], {'emoji': f'e{i}'}), {}) for i in range(n)])
    show('12 people react at once', a, 'reactions kept', sql(f"select json_array_length(reactions::json) from cohort_chat_messages where id={F['message']}"), n)

    a = together([(('POST', f"/sessions/{M['storm_session_id']}/attendance/join", one, {}), {})] * n)
    show('one class entry sent 12 times', a, 'attendance rows', sql(f"select count(*) from classroom_attendances where user_id={me} and session_id='{M['storm_session_id']}'"), 1)

    part = os.urandom(3 * 1048576)
    up = json.loads(call('POST', '/teacher/recordings/uploads/init', TEACHER, {
        'title': 'race', 'filename': 'a.mp4', 'total_size_bytes': len(part), 'total_chunks': 1, 'chunk_size_bytes': len(part)})[2])['upload_id']
    call('POST', f'/teacher/recordings/uploads/{up}/chunk', TEACHER, {'chunk_index': 0}, {'chunk_file': ('p', 'application/octet-stream', part)})
    a = together([(('POST', f'/teacher/recordings/uploads/{up}/complete', TEACHER, {}), {})] * n)
    show('one finished upload sent 12 times', a, 'recordings', sql("select count(*) from session_recordings where title='race'"), 1)

    big = call('POST', '/teacher/recordings/uploads/init', TEACHER, {'title': 'huge', 'filename': 'a.mp4', 'total_size_bytes': 10 ** 13, 'total_chunks': 5000})
    print(f'      announcing a 10,000 GB video: status {big[0]}')
