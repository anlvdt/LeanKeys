import re,sys,json
# Regenerates leankeys/LeanKeysKit/Tools/VietnameseCharsetTables.swift.
# Usage: curl -sLO https://raw.githubusercontent.com/vn-input/ibus-unikey/master/ukengine/data.cpp
#        python3 parse.py && python3 gen.py && cp VietnameseCharsetTables.swift ../../leankeys/LeanKeysKit/Tools/
src=open('data.cpp','rb').read()
def block(start_marker,end_marker):
    s=src.index(start_marker); e=src.index(end_marker,s); return src[s:e]
def tokens(b):
    # strip comments
    b=re.sub(rb'//[^\n]*',b'',b); b=re.sub(rb'/\*.*?\*/',b'',b,flags=re.S)
    out=[]
    for m in re.finditer(rb"'(\\.|[^'])'|0x[0-9a-fA-F]+",b):
        t=m.group(0)
        if t.startswith(b"'"):
            c=m.group(1)
            out.append(c[1] if c.startswith(b'\\') else c[0])
        else: out.append(int(t,16))
    return out
uni=tokens(block(b'UnicodeChar UnicodeTable',b'};'))
sb=block(b'unsigned char SingleByteTables',b'UKWORD DoubleByteTables')
names=re.findall(rb'^//\s*(\S+)',sb,flags=re.M)
parts=re.split(rb'\n//[^\n]*\n',sb)
db=block(b'UKWORD DoubleByteTables',b'UnicodeChar UnicodeTable')
N=len(uni)
print(N,file=sys.stderr)
allt=tokens(sb)
dbt=tokens(db)
print(len(allt),len(allt)/N, len(dbt)/N, names, re.findall(rb'^//\s*(\S+)',db,flags=re.M),file=sys.stderr)
json.dump({'uni':uni,'single':[allt[i*N:(i+1)*N] for i in range(len(allt)//N)],'double':[dbt[i*N:(i+1)*N] for i in range(len(dbt)//N)]},open('tables.json','w'))
