import { decodeElementProps } from './element.mjs';
const freeze = x => { const stack=[x]; while(stack.length){const v=stack.pop();if(v&&typeof v==='object'&&!Object.isFrozen(v)){stack.push(...Object.values(v));Object.freeze(v);}}return x; };
export function canonicalOp(op) { return freeze({...op,props:op.props===null||op.props===undefined?op.props:decodeElementProps(op.props)}); }
export class CanonicalMirror {
  #cache=new Map();
  constructor(client) { this.client=client; const self=this;
    this.nodes=Object.freeze({get:id=>self.get(id),has:id=>self.get(id)!==undefined,values:function*(){for(const id of client.canonicalIds()) yield self.get(id);},[Symbol.iterator]:function*(){for(const id of client.canonicalIds()) yield [id,self.get(id)];}});
    this.routerNodes=Object.freeze({values:function*(){for(const id of client.canonicalRouters()) yield self.get(id).props.router;}});
  }
  accepted(generation) { this.generation=generation; this.#cache.clear(); }
  get(id) { if(!this.#cache.has(id)){const n=this.client.canonicalNode(id); this.#cache.set(id,n===null?undefined:freeze({...n,props:n.props?decodeElementProps(n.props):null}));} return this.#cache.get(id); }
  roots(){return this.client.canonicalRoots().map(id=>this.get(id));}
  preorder(id){const out=[],stack=[id]; while(stack.length){const n=this.get(stack.pop()); if(!n) throw new Error('canonical query returned missing child'); out.push(n); for(let i=n.children.length-1;i>=0;i--) stack.push(n.children[i]);} return out;}
  labels(){return this.roots().flatMap(r=>this.preorder(r.id)).map(n=>[n.id,label(n)]);}
  findButton(text){return this.roots().flatMap(r=>this.preorder(r.id)).find(n=>(n.type==='element'&&n.props.events.includes('click'))&&n.label===text)??null;}
}
export { CanonicalMirror as ViewMirror };
export function label(n){return n.type==='element'?`element:${n.props.content.kind}:${n.label}`:n.type==='text'?`text:${n.value}`:n.type;}
