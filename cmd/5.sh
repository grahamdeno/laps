sleep 5; F=$(ls -t ~/Library/Logs/DiagnosticReports/RecapLaps* | head -1); echo $F
python3 - "$F" <<'P'
import json,sys
t=open(sys.argv[1]).read(); h,b=t.split('\n',1); d=json.loads(b)
print(d.get('exception'),d.get('termination'),d.get('asi'))
print(json.dumps(d.get('lastExceptionBacktrace',[])[:0]))
im=d['usedImages']
for th in d['threads']:
    if th.get('triggered'):
        for f in th['frames'][:28]: print(im[f['imageIndex']].get('name'),f.get('symbol'),f.get('sourceFile'),f.get('sourceLine'))
for f in d.get('lastExceptionBacktrace',[])[:20]: print('EX',im[f['imageIndex']].get('name'),f.get('symbol'),f.get('sourceLine'))
P
