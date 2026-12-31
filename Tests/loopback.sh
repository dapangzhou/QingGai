#!/bin/bash
# Optional real HTTP path with an ephemeral 127.0.0.1 stub. No key, model, or external server.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc -swift-version 5 -parse-as-library -whole-module-optimization Sources/{Engine,Context,Policy,Audit,Services,ModelAPI,V4Core}.swift Tests/LoopbackChecks.swift -o "$tmp/loopback"
ulimit -c 0
python3 - "$tmp/loopback" <<'PY'
import http.server, subprocess, json, sys, threading
calls=[]
class Test(http.server.BaseHTTPRequestHandler):
 def log_message(self, *args): pass
 def do_POST(self):
  assert self.path=='/v1/chat/completions'
  assert not any(k in self.headers for k in ('Authorization','x-api-key','api-key'))
  body=json.loads(self.rfile.read(int(self.headers['Content-Length'])))
  assert 'demo@example.org' not in str(body) and '⟪隐私0⟫' in str(body)
  name=body['model']
  calls.append(name)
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
assert calls==['normal','stream','review','review','busy','busy','detached','interrupt','redirect','missing','rate','auth','oversize','unknownSize','longLine'],calls
print('PASS 15 local requests, oversized replies blocked, detached review skipped, zero credential headers, no redirect or silent retry')
PY
