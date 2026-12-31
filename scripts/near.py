import struct,sys,bisect
d=open(sys.argv[1],'rb').read(); m=struct.unpack('<I',d[:4])[0]; assert m==0xfeedfacf,hex(m)
n=struct.unpack('<I',d[16:20])[0]; o=32
for _ in range(n):
    c,s=struct.unpack('<II',d[o:o+8])
    if c==2: so,ns,sto,_s=struct.unpack('<IIII',d[o+8:o+24])
    o+=s
S=[]
for i in range(ns):
    x,t,se,de,v=struct.unpack('<IBBHQ',d[so+16*i:so+16*i+16])
    if t&0xe==0xe and not t&0xe0:
        e=d.index(b'\0',sto+x); S.append((v,d[sto+x:e].decode()))
S.sort(); print(len(S))
for a in map(int,sys.argv[2:]):
    a+=0x100000000; i=bisect.bisect_right(S,(a-4,'~'))
    print('==',hex(a))
    for v,s in S[max(0,i-9):i+4]: print('->' if v==S[i-1][0] else '  ',hex(v),a-v,s)
