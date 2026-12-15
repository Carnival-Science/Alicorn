import os, re, statistics, subprocess, sys
ROUNDS=10
exes={'copied':sys.argv[1],'mapped':sys.argv[2]}
for windows in ('1','2'):
    for names in ('ja','ko','ja,zh-hans,ko,ar'):
        results={v:[] for v in exes}
        for r in range(ROUNDS):
            for v in list(exes)[::1 if r%2==0 else -1]:
                p=subprocess.run([exes[v],'mem',windows,names],capture_output=True,text=True,encoding='utf-8',errors='replace',check=True)
                results[v].append(p.stdout)
        for v,outputs in results.items():
            mems=[dict(re.findall(r'(\w+)=(-?\d+)',re.search(r'^mem .*$',o,re.M).group(0))) for o in outputs]
            line='windows=%s %-18s %-6s private=%.2fMiB resident=%.2fMiB'%(windows,names,v,*(statistics.median(int(m[k]) for m in mems)/1048576 for k in ('private','resident')))
            uses={}
            for o in outputs:
                for w,name,first,again,notdef,draw in re.findall(r'use window=(\d+) name=(\S+) first=([\d.]+) again=([\d.]+) notdef=(\d+) draw=([\d.]+)',o):
                    uses.setdefault((w,name),[]).append(float(first))
            for (w,name),values in uses.items():
                line+=' | w%s %s first=%.2f [%.2f..%.2f]'%(w,name,statistics.median(values),min(values),max(values))
            print(line,flush=True)
