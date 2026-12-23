import struct, sys, hashlib
def read(p):
    d=open(p,'rb').read()
    pe=struct.unpack_from('<I',d,0x3c)[0]
    n=struct.unpack_from('<H',d,pe+6)[0]; opt=struct.unpack_from('<H',d,pe+20)[0]
    o=pe+24
    dirs=[struct.unpack_from('<II',d,o+112+8*i) for i in range(16)]
    secs=[]
    for i in range(n):
        s=o+opt+40*i
        name=d[s:s+8].rstrip(b'\0').decode()
        vs,va,rs,ro=struct.unpack_from('<IIII',d,s+8)
        secs.append((name,vs,va,rs,ro))
    def off(r):
        for _,vs,va,rs,ro in secs:
            if va<=r<va+max(vs,rs): return r-va+ro
    cstr=lambda r: d[off(r):d.index(b'\0',off(r))].decode()
    e=off(dirs[0][0]); cnt=struct.unpack_from('<I',d,e+24)[0]; names=struct.unpack_from('<I',d,e+32)[0]
    exports=sorted(cstr(struct.unpack_from('<I',d,off(names)+4*i)[0]) for i in range(cnt))
    imports={}
    i=off(dirs[1][0])
    while True:
        oft,_,_,nm,ft=struct.unpack_from('<IIIII',d,i)
        if not nm: break
        t=off(oft or ft); fs=[]
        while (v:=struct.unpack_from('<Q',d,t)[0]):
            fs.append(str(v&0xffff) if v>>63 else cstr(v+2)); t+=8
        imports[cstr(nm).lower()]=sorted(fs); i+=20
    return exports,imports,{s[0]:s[1] for s in secs}
r={n:read(f'{n}/wgpu_native.dll') for n in ('shipped','stock','hint')}
for n,(e,i,s) in r.items():
    print(n,'exports',len(e),'import dlls',len(i),'functions',sum(map(len,i.values())),s)
base=r['shipped']
for n in ('stock','hint'):
    e,i,_=r[n]
    print(n,'same exports:',e==base[0],'same imports:',i==base[1])
    if i!=base[1]:
        for k in set(i)|set(base[1]):
            a,b=set(base[1].get(k,[])),set(i.get(k,[]))
            if a!=b: print(' ',k,'only shipped',a-b,'only',n,b-a)
