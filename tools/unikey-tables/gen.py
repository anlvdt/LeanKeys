import json
t=json.load(open('tables.json'))
N=186
uni=t['uni'][:N]
singles=dict(zip(['tcvn3','vps','viscii','bkhcm1','vietwareF','isc'],t['single']))
doubles=dict(zip(['vniWindows','bkhcm2','vietwareX','vniMac'],t['double'][:4]))
def arr(xs,w):
    xs=xs[:N]
    lines=[]
    for i in range(0,len(xs),12):
        lines.append('        '+', '.join(('0x%0'+str(w)+'X')%x for x in xs[i:i+12])+',')
    return '\n'.join(lines)
out=['// GENERATED from UniKey vnconv tables (ibus-unikey ukengine/data.cpp, GPL-2.0-or-later).',
'// Order: UniKey\'s 186 standard Vietnamese letters (upper, lower pairs, A..z). Do not edit by hand.',
'',
'enum VietnameseCharsetTables {',
'    static let unicode: [UInt32] = [',arr(uni,4),'    ]','']
for k,v in singles.items():
    out+=['    static let %s: [UInt8] = ['%k,arr(v,2),'    ]','']
for k,v in doubles.items():
    out+=['    static let %s: [UInt16] = ['%k,arr(v,4),'    ]','']
out[-1:]=[]
out.append('}')
open('VietnameseCharsetTables.swift','w').write('\n'.join(out)+'\n')
# sanity: duplicates per charset
for k,v in list(singles.items())+list(doubles.items()):
    seen={}
    d=[]
    for i,c in enumerate(v[:N]):
        if c==0: d.append(('ZERO',chr(uni[i]))); continue
        if c in seen: d.append((chr(uni[seen[c]]),chr(uni[i])))
        else: seen[c]=i
    print(k,len(d),d[:8])
