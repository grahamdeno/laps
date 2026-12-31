"""Trains the small tagger that tells "read" from "read" and "the live system" from "to live" (tags.txt), so the device needs no spaCy.
Reads tagged.pkl: (_, sentences), each a list of (word, tag, _), made by running the kit's own tagger (spaCy en_core_web_sm) over public text. Writes tagger.json for make_words.py.
Not needed for a build: the word files are in the repo. On 6,000 sentences it never saw, about 10 words in 10,000 got a different sound from the kit's."""
import pickle,random,collections,json,sys,time
C,T=pickle.load(open('tagged.pkl','rb')); random.seed(3)
n=len(T); test=T[:6000]; train=T[6000:]
def shape(w): return 'A' if w.isupper() and len(w)>1 else 'I' if w.isupper() else 'C' if w[:1].isupper() else 'l'
def feats(i,w,lw,p1,p2):
    L=lw[i]
    g=lambda k: lw[k] if 0<=k<len(lw) else '^' if k<0 else '$'
    a,b,c,d=g(i-1),g(i+1),g(i-2),g(i+2)
    first='1' if i==0 or lw[i-1]=='.' else '0'
    return ['w'+L,'s'+L[-3:],'z'+L[-2:],'p'+L[:2],'h'+shape(w[i])+first,'t'+p1,'u'+p1+' '+p2,'v'+p1+' '+L,'a'+a,'b'+b,'c'+c,'d'+d,'e'+b[-3:],'f'+a[-3:],'g'+a+' '+L,'i'+L+' '+b,'j'+p1+' '+b[-3:]]
cnt=collections.defaultdict(collections.Counter)
for s in train:
    for w,t,_ in s: cnt[w][t]+=1
sure={}
for w,c in cnt.items():
    N=sum(c.values()); t,k=c.most_common(1)[0]
    if N>=15 and k/N>=.995: sure[w]=t
tags=sorted({t for c in cnt.values() for t in c})
W=collections.defaultdict(lambda: collections.defaultdict(float)); tot=collections.defaultdict(lambda: collections.defaultdict(float)); st=collections.defaultdict(lambda: collections.defaultdict(int)); I=0
def score(F):
    sc=collections.defaultdict(float)
    for f in F:
        x=W.get(f)
        if x:
            for t,v in x.items(): sc[t]+=v
    return max(tags,key=lambda t:(sc[t],t)) if sc else 'NN'
t0=time.time()
for it in range(6):
    random.shuffle(train); ok=0; m=0
    for s in train:
        w=[x[0] for x in s]; lw=[x.lower() for x in w]; p1=p2='^'
        for i,(x,t,_) in enumerate(s):
            g=sure.get(x)
            if g is None:
                I+=1; F=feats(i,w,lw,p1,p2); g=score(F); m+=1; ok+=g==t
                if g!=t:
                    for f in F:
                        d=W[f]
                        for tt,v in ((t,1.),(g,-1.)):
                            tot[f][tt]+=(I-st[f][tt])*d[tt]; st[f][tt]=I; d[tt]+=v
            p2,p1=p1,g
    print(it,ok/m,time.time()-t0,flush=True)
F={}
for f,d in W.items():
    o={}
    for t,v in d.items():
        a=(tot[f][t]+(I-st[f][t])*v)/I
        q=round(a*100)
        if abs(q)>=8: o[t]=q
    if o: F[f]=o
json.dump(dict(tags=tags,sure=sure,weights=F),open('tagger.json','w'),ensure_ascii=False,separators=(',',':'))
print(len(F),len(sure))
pickle.dump(test,open('test.pkl','wb'))
