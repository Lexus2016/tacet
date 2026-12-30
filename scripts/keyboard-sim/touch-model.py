# Touch-noise simulation: how many letters land on the wrong key, with fixed key borders and with borders
# that lean towards the letter the dictionary expects next. Horizontal noise only, Gaussian.
import struct, random, math, sys, unicodedata, collections
R='/Users/admin/_Projects/TypeWhisperLite/'
lang=sys.argv[1]
ROWS={'uk':['йцукенгшщзхї','фівапролджє','ячсмитьбюґ'],'ru':['йцукенгшщзхъ','фывапролджэ','ячсмитьбюё']}[lang]
data=open(R+f'ios/Keyboard/Lexicons/lexicon-{lang}.twlx','rb').read(); _,terms,_,table,strings,_=struct.unpack('<6I',data[8:32])
best=collections.defaultdict(int)
for i in range(terms):
    o,l,f=struct.unpack('<3I',data[table+i*12:table+i*12+12])
    if f<1100: continue
    w=data[strings+o:strings+o+l].decode()
    for k in range(1,len(w)+1):
        p=w[:k]
        if f>best[p]: best[p]=f
pos={}
for r,row in enumerate(ROWS):
    for c,ch in enumerate(row): pos[ch]=(r,c)
words=[]
for line in open(R+f".build/keyboard-sim/tatoeba/{'ukr' if lang=='uk' else 'rus'}.tsv",encoding='utf-8'):
    p=line.rstrip('\n').split('\t')
    if len(p)==3 and int(p[0])%2==1:
        for w in p[2].lower().split():
            w=w.strip('.,!?«»"():;—-')
            if len(w)>=2 and all(ch in pos for ch in w): words.append(w)
    if len(words)>40000: break
def run(sigma, rule):
    rnd=random.Random(7); wrong=flips_good=flips_bad=total=wordbad=0
    for w in words:
        typed=''; bad=False
        for ch in w:
            r,c=pos[ch]; x=c+rnd.gauss(0,sigma); k=min(len(ROWS[r])-1,max(0,round(x))); u=x-k  # offset in key widths, -0.5..0.5
            geo=ROWS[r][k]; out=geo
            n=k+(1 if u>0 else -1)
            if rule and typed and 0<=n<len(ROWS[r]):
                alpha,smodel,umin=rule; a=abs(u)
                if a>=umin:
                    w1=best.get(typed+geo,500); w2=best.get(typed+ROWS[r][n],500)
                    if alpha*2.303*(w2-w1)/1000 > (1-2*a)/(2*smodel*smodel): out=ROWS[r][n]
            if out!=geo:
                if out==ch: flips_good+=1
                elif geo==ch: flips_bad+=1
            total+=1
            if out!=ch: wrong+=1; bad=True
            typed+=ch   # the user notices and continues with the intended word (prefix of the true word)
        wordbad+=bad
    return wrong/total*100, wordbad/len(words)*100, flips_good, flips_bad
for sigma in (0.22,0.28,0.34):
    base=run(sigma,None); print(f'sigma {sigma}: fixed borders letters wrong {base[0]:.2f}% words with a wrong letter {base[1]:.1f}%')
    for rule in ((0.5,0.3,0.25),(0.5,0.3,0.15),(0.7,0.3,0.2),(1.0,0.3,0.2),(1.0,0.3,0.1),(1.0,0.35,0.0)):
        r=run(sigma,rule); print(f'   alpha {rule[0]} model-sigma {rule[1]} min-offset {rule[2]}: letters {r[0]:.2f}% words {r[1]:.1f}%  fixed {r[2]} broke {r[3]}')
