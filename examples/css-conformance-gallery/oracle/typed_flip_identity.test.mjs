import test from 'node:test';
import assert from 'node:assert/strict';
import {readTypedFlipIdentity,typedFlipReachedLane} from './typed_flip_identity.mjs';

function fixture() {
  const elements = new Map();
  const session = {mirror:{nodes:new Map()},renderer:{element:id=>elements.get(id)}};
  const element = {isConnected:true,getAttribute:name=>name==='data-lane'?'left':name==='data-flip-id'?'stale-identity':null};
  session.mirror.nodes.set(7,{id:7,props:{flip:{identity:'accepted-card'}}});
  elements.set(7,element);
  return {session,elements,element};
}
test('identity comes from accepted typed props and its renderer element',()=>{
  const {session,element}=fixture();
  assert.equal(readTypedFlipIdentity(element,session),'accepted-card');
  assert.equal(typedFlipReachedLane({identity:'accepted-card',lane:'left'},session),true);
  assert.equal(typedFlipReachedLane({identity:'stale-identity',lane:'left'},session),false);
  assert.throws(()=>readTypedFlipIdentity({...element},session),/no accepted typed/);
  assert.throws(()=>typedFlipReachedLane({identity:undefined,lane:'left'},session),/requires typed/);
  session.mirror.nodes.get(7).props.flip.identity=undefined;
  assert.throws(()=>readTypedFlipIdentity(element,session),/Invalid accepted/);
});
test('missing, disconnected and wrong-lane nodes cannot pass the move gate',()=>{
  const {session,element}=fixture();
  assert.equal(typedFlipReachedLane({identity:'accepted-card',lane:'right'},session),false);
  element.isConnected=false;
  assert.equal(typedFlipReachedLane({identity:'accepted-card',lane:'left'},session),false);
  session.mirror.nodes.clear();
  assert.equal(typedFlipReachedLane({identity:'accepted-card',lane:'right'},session),false);
});
test('identity survives replacement node ids and rejects ambiguous accepted nodes',()=>{
  const {session,elements,element}=fixture();
  session.mirror.nodes.clear();elements.clear();
  session.mirror.nodes.set(19,{id:19,props:{flip:{identity:'accepted-card'}}});
  elements.set(19,{...element,getAttribute:()=> 'right'});
  assert.equal(typedFlipReachedLane({identity:'accepted-card',lane:'right'},session),true);
  session.mirror.nodes.set(20,{id:20,props:{flip:{identity:'accepted-card'}}});
  assert.throws(()=>typedFlipReachedLane({identity:'accepted-card',lane:'right'},session),/Ambiguous/);
});
