import {actualCodec} from './actual-codec.mjs';
/** Actual C/Wasm parser and mirror fixture. No JS semantic reply decoder or transitions. */
import {createRequire} from 'node:module';
const path=process.env.LAKEPORT_TEST_CANONICAL_HOST;
if(!path) throw Error('Run tests with run_web_fixture_units.sh (actual C/Wasm fixture required)');
const module=await createRequire(import.meta.url)(path)();
const decoder=new TextDecoder();
export class CanonicalHost {
 constructor(){this.codec=actualCodec();this.handle=module._fixture_new();if(!this.handle)throw Error('fixture allocation');}
 bytes(bytes,fn){const p=module._malloc(bytes.length||1);try{module.HEAPU8.set(bytes,p);return fn(p);}finally{module._free(p);}}
 error(){let p=module._fixture_error(),end=p;while(module.HEAPU8[end])end++;return decoder.decode(module.HEAPU8.subarray(p,end));}
 accept(pub,held=new Uint8Array(),epoch={owner:42,lifetime:1,reload:1},seq=0,refused=false){this.bytes(pub,p=>this.bytes(held,h=>{if(!module._fixture_accept(this.handle,p,pub.length,h,held.length,+refused,epoch.owner,epoch.lifetime,epoch.reload,seq))throw Error(this.error() || 'C canonical rejection');}));return this.query(0);}
 query(kind,id=0){const p=module._fixture_query(this.handle,kind,id);if(!p)throw Error('canonical projection failed');return JSON.parse(decoder.decode(module.HEAPU8.slice(p,p+module._fixture_size())));}
 canonicalNode(id){return this.query(1,id);} canonicalRoots(){return this.query(2);} canonicalIds(){return this.query(3);} canonicalRouters(){return this.query(4);}
 canonicalObserveInput(id,gen,text){return this.bytes(new TextEncoder().encode(text),p=>{if(!module._fixture_observe(this.handle,id,gen,p,new TextEncoder().encode(text).length))throw Error(this.error() || 'C canonical rejection');return true;});}
 dispose(){module._fixture_free(this.handle);}
}
