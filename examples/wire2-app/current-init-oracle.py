#!/usr/bin/env python3
"""Test-only independent schema-3 layout writer. No Lean execution or output input.
Semantic tree authored from AppRender/ViewApi initial state; retained header and
app descriptor remain literal fixtures. This is not framework compatibility code.
"""
import struct, re, json, hashlib
from pathlib import Path
U=lambda n:struct.pack('<I',n)
def nat(n):
 b=n.to_bytes((n.bit_length()+7)//8,'little'); return U(len(b))+b
def N(n):return b'\x03'+nat(n)
def S(s):
 b=s.encode();return b'\x06'+U(len(b))+b
def pair(a,b):return b'\x08'+a+b
def record(*xs):
 r=b'\0'
 for x in reversed(xs):r=pair(x,r)
 return r
def ctor(i,t,x):return b'\x10'+nat(i)+nat(t)+x
def seq(xs):
 if not xs:return ctor(1,0,b'\0')
 if len(xs)==1:return ctor(1,1,xs[0])
 k=len(xs)//2;return ctor(1,2,pair(seq(xs[:k]),seq(xs[k:])))
def props(kind,label='',enabled=True,value='',error='Required'):
 content={'div':ctor(3,0,N(0)),'button':ctor(3,1,b'\0'),
 'input':ctor(3,2,record(S(value),b'\0',b'\x0d' if error is None else b'\x0e'+S(error),S(''),N(0)))}[kind]
 bindings=seq([record(N(0),b'\0')]) if kind=='button' else seq([])
 return ctor(4,0,record(content,S(label),b'\x02' if enabled else b'\x01',bindings,b'\x0d',b'\x0d',record(S(''),seq([]),seq([])),b'\x0d',b'\x0d'))
def raw(tag,nums=(),texts=(),payload=None):
 return U(tag)+U(len(nums))+b''.join(U(n) for n in nums)+U(len(texts))+b''.join(U(len(t.encode()))+t.encode() for t in texts)+(U(0) if payload is None else U(1)+U(len(payload))+payload)
def text(s):return ('text',s,[])
def button(s):return ('button',s,[text(s)])
def div(*cs):return ('div','',list(cs))
TREE=div(div(text('0'),button('Increment')),div(('input','Name',[]),button('Submit')),div(div(text('One'),button('Remove')),div(text('Two'),button('Remove'))),button('Search'),text('none'))
def frame():
 path=Path(__file__).with_name('EntryWitnesses.lean');s=path.read_text(); case=s.split('def case_23')[1].split('def case_24')[0]
 old=bytes(map(int,re.search(r'\[76,80,82,84,[0-9,]+\]',case).group()[1:-1].split(',')))
 # Literal unchanged reply header record and descriptor extracted by layout.
 pos=16; records=[]
 for _ in range(int.from_bytes(old[12:16],'little')):
  start=pos;tag,n=struct.unpack_from('<II',old,pos);pos+=8+4*n
  nt=int.from_bytes(old[pos:pos+4],'little');pos+=4
  for _ in range(nt):l=int.from_bytes(old[pos:pos+4],'little');pos+=4+l
  present=int.from_bytes(old[pos:pos+4],'little');pos+=4
  if present:l=int.from_bytes(old[pos:pos+4],'little');pos+=4+l
  records.append((tag,old[start:pos]))
 nodes=[]
 def alloc(tree,parent=None,index=0):
  i=len(nodes);kind,label,children=tree;nodes.append((kind,label,parent,index,[]))
  for j,c in enumerate(children):nodes[i][4].append(alloc(c,i,j))
  return i
 alloc(TREE)
 ops=[raw(0x2610,[i],[label]) if kind=='text' else raw(0x261a,[i],payload=props(kind,label)) for i,(kind,label,_,_,_) in enumerate(nodes)]
 for _,_,_,_,children in nodes:
  for i in children:
   _,_,parent,index,_=nodes[i];ops.append(raw(0x2615,[i,1,parent,index]))
 rs=[records[0][1]]+ops+[records[-1][1]]
 return b'LPRT'+U(2)+U(3)+U(len(rs))+b''.join(rs),len(ops)
if __name__=='__main__':
 b,n=frame();print(json.dumps({'size':len(b),'ops':n,'sha256':hashlib.sha256(b).hexdigest(),'bytes':list(b)}))
