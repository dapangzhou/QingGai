#!/bin/bash
# Optional real HTTP path with an ephemeral 127.0.0.1 stub. No key, model, or external server.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc -swift-version 5 -target arm64-apple-macosx14.0 -D QINGGAI_LOOPBACK -parse-as-library -whole-module-optimization Sources/*.swift Tests/LoopbackChecks.swift -o "$tmp/loopback"
ulimit -c 0
python3 - "$tmp/loopback" <<'PY'
import http.server, subprocess, json, sys, threading, time
from pathlib import Path
calls=[]
events=Path(sys.argv[1]).parent
studio=['unchanged','cosmetic','switch','off','profile','project','rule','turn','single','draft','undo','retry','leavePage']
scopes={'shift':[1,1,0,0,0,0], 'isolate':[1,1,0,0,0,0], 'selection':[0]*6,
        'reference':[1,1,0,0,0,0], 'panel':[1,1,1,1,0,0], 'standard':[1]*6}
class Test(http.server.BaseHTTPRequestHandler):
 def log_message(self, *args): pass
 def do_POST(self):
  assert self.path=='/v1/chat/completions'
  assert not any(k in self.headers for k in ('Authorization','x-api-key','api-key'))
  body=json.loads(self.rfile.read(int(self.headers['Content-Length'])))
  name=body['model']
  calls.append(name)
  if name in studio:
   raw=str(body)
   assert all(x in raw for x in ('首轮演示','工作台上文','工作台项目','工作台偏好','工作台回答'))
   assert '新保护词' not in raw
   assert ('candidate' in raw) == (calls.count(name)==2)
   reply='KEEP' if calls.count(name)==2 else '请整理首轮演示的学习笔记。'
   if calls.count(name)==1:
    (events/(name+'.ready')).touch()
    for _ in range(500):
     if (events/(name+'.ack')).exists():break
     time.sleep(.01)
    else:raise RuntimeError('waiting for fixture change')
  elif name in ('late','budgetFirst','budgetReview'):
   reply='KEEP' if calls.count(name)==2 else '请整理首轮演示的学习笔记。'
  elif name in scopes:
   raw=str(body)
   seen=[marker in raw for marker in ('外部木棉','外部雪松','偏好星河','项目梧桐','历史松树','助手银杏')]
   assert seen == scopes[name] and '请整理笔记。' in raw, (name, seen)
   assert ('candidate' in raw) == (calls.count(name)%2==0)
   reply='KEEP' if calls.count(name)%2==0 else '请按主题整理笔记。'
  else:
   assert 'demo@example.org' not in str(body) and '⟪隐私0⟫' in str(body)
   reply='请润色这句话，邮箱 ⟪隐私0⟫。'
  data='';status=200;stream=False
  if name=='missing':reply='请帮我润色这句话，保留邮箱。'
  if name=='review' and calls.count(name)==2:reply='KEEP'
  if name=='busy' and calls.count(name)==2:status=429
  if name=='rate':status=429
  if name=='auth':status=401
  if name=='redirect':status=307
  if name in ['interrupt','stream']:
   assert body['stream']
   stream=True
   data='data: '+json.dumps(dict(choices=[dict(delta=dict(content=reply),finish_reason='stop')]))+'\n\n'
   if name!='interrupt':data+='data: [DONE]\n\n'
  else:data=json.dumps(dict(choices=[dict(message=dict(content=reply),finish_reason='stop')]))
  if name in ('oversize','unknownSize'):data += ' '*4000001
  if name=='longLine':stream=True;data='data: '+'x'*4000001
  self.send_response(status)
  if name=='oversize':self.send_header('Content-Length',str(len(data.encode())))
  if status==307:self.send_header('Location','/forbidden')
  self.send_header('Content-Type','text/event-stream' if stream else 'application/json')
  self.end_headers()
  try:self.wfile.write(data.encode())
  except (BrokenPipeError,ConnectionResetError):
   if name not in ('oversize','unknownSize','longLine'):raise
with http.server.HTTPServer(('127.0.0.1',0),Test) as server:
 t=threading.Thread(target=server.serve_forever,daemon=True);t.start()
 try:subprocess.run([sys.argv[1],str(server.server_port)],check=True,timeout=45)
 finally:server.shutdown();t.join()
assert calls[:15]==['normal','stream','review','review','busy','busy','detached','interrupt','redirect','missing','rate','auth','oversize','unknownSize','longLine'],calls
assert calls[15:39]==[name for name in scopes for _ in range(4)],calls
assert calls[39:]==[name for name in studio for _ in range(2 if name in ('unchanged','cosmetic','undo','retry','leavePage') else 1)]+['late','budgetReview'],calls
print('PASS studio first + review for unchanged, cosmetic, undo, retry and leavePage, 8 revoked reviews and 1 late change stopped, 2 revoked confirmations sent zero requests')
print('PASS 24 additional loopback requests with expected scope markers')
print('PASS 15 local requests, oversized replies blocked, detached review skipped, zero credential headers, no redirect or silent retry')
PY
