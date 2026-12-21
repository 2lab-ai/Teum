#!/usr/bin/env bash
# /usr/bin/python3 + GTK3/WebKitGTK 4.1 on Ubuntu 24.04 x86-64.
# Usage: ./run.sh path/to/Teum-linux-x86_64 path/to/empty-output
set -euo pipefail
umask 077
dir=$(cd "$(dirname "$0")" && pwd)
package=$(cd "$1" && pwd)
mkdir -p "$2"
out=$(cd "$2" && pwd)
[[ -x "$package/Teum" && -x "$package/teum-engine" ]]
[[ ! -e "$out/frames" && ! -e "$out/markers.jsonl" ]]
export TEUM_HOME="$(mktemp -d /tmp/teum-synthetic.XXXXXXXX)"
export HOME="$TEUM_HOME" XDG_CONFIG_HOME="$TEUM_HOME/config" XDG_CACHE_HOME="$TEUM_HOME/cache"
export XDG_DATA_HOME="$TEUM_HOME/data" XDG_RUNTIME_DIR="$TEUM_HOME/runtime" TEUM_FRAMES="$out/frames"
mkdir -m 700 "$XDG_RUNTIME_DIR" "$TEUM_FRAMES"
export PYTHONDONTWRITEBYTECODE=1 PYTHONNOUSERSITE=1 LANG=C.UTF-8 TZ=Asia/Seoul
export WEBKIT_DISABLE_DMABUF_RENDERER=1 LIBGL_ALWAYS_SOFTWARE=1 GDK_BACKEND=x11 GDK_SCALE=4
/usr/bin/python3 - "$package" "$dir" "$out" <<'PY'
from datetime import datetime, timedelta
import hashlib, json, os, subprocess, sys, struct
from pathlib import Path
package, drivers, out = map(Path,sys.argv[1:])
engine = package/'teum-engine'
digest = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
assert json.loads((package/'version.json').read_text()) == dict(version='1.0.1',build='17',tag='v1.0.1')
assert digest(engine) == '7ec85a66e50c8b8b6a1eeca58cfca11f2fcb449048ee5eb0cb1d6ffd59d707fc'
assert digest(package/'Teum') == '96736393a6564e7c076bbe8a38a81eb22051f2508844d8dd82d0d7a7abc1adb9'
assert digest(package/'ui/app.js') == 'f414fb7159e39c8183a77e6cc8bcafd63382e46333e3e31ca55eb4683c693865'

def call(**request):
    data=json.loads(subprocess.check_output([str(engine)],input=json.dumps(request).encode(),timeout=30))
    if 'notes' not in data or data.get('repo') or data.get('error'):
        raise RuntimeError('Unexpected journal state')
    return data

state = call(op='state')
assert not state['notes'] and not state['ddays']
now = datetime.now()
note = '강을 따라 달리다 노을을 만났다.'
ride = '한강 자전거 여행'
due = (now + timedelta(days=7)).date().isoformat()
for distance, text in [(18,'자전거 길을 따라 잠깐 산책했다.'),(11,'오랜만에 타이어에 바람을 넣었다.'),
                       (6,'자전거 점검을 마쳤다.'),(4,'한강까지 가는 길을 찾았다.'),(3,'동네 공원에서 자전거를 탔다.'),
                       (2,'한강 바람이 선선했다.'),(1,'자전거에 조명을 달았다.'),(0,note)]:
    stamp = int((now-timedelta(days=distance)).timestamp()*1000)
    call(op='save',date=stamp,text=text)

args = ['dbus-run-session','--','xvfb-run','-a','-s','-screen 0 4000x2600x24 -nolisten tcp',
        '/usr/bin/python3',str(drivers/'capture.py'),str(package/'Teum')]
subprocess.run(args,check=True,timeout=540)
state=call(op='state')
assert len(state['notes']) == 8 and sum(n['text']==note for n in state['notes']) == 1
assert len(state['ddays']) == 1
event=state['ddays'][0]
assert event['title']==ride and event['day']==due and event['label']=='D-7', event
files=sorted((out/'frames').glob('*.png'))
markers=[json.loads(line) for line in (out/'markers.jsonl').read_text().splitlines()]
assert len(files)==len(markers)==171, (len(files),len(markers))
sizes={struct.unpack('>II',path.read_bytes()[16:24]) for path in files}
assert sizes == {(2648,1840)}, sizes
assert all(m['frame']==i and m['dpr']==4 and m['viewport']==[662,460] for i,m in enumerate(markers))
assert all(path.stat().st_size>8000 for path in files)
keys=[12,40,53,68,86,117,157]
assert len({digest(files[i]) for i in keys})==len(keys), 'Unexpected repeat in keyframes'
report={'package':'Teum Linux x86_64 v1.0.1 (17)','engine_sha256':digest(engine),
        'capture':'WebKitGTK, Xvfb, isolated journal and no linked account',
        'css_size':[662,460],'pixels':[2648,1840],'dpr':4,'fps':12.5,'frames':len(files),
        'start_local':now.isoformat(),'today_note':note,'dday':{k:event[k] for k in ('title','day','label')},
        'calendar_sample':12,'form_sample':86,'saved_sample':117,'today_sample':157,
        'events':{m['mark']:m['frame'] for m in markers if m['mark']}}
(out/'verified.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
print(json.dumps(report,ensure_ascii=False,indent=2))
PY
