// Actual application C codec for synthetic kernel/dispatch models; not runtime conformance.
import fs from 'node:fs';
import {createCanonicalCodec} from '../../web-runtime/canonical-codec.mjs';
import {attachRuntime} from '../../web-runtime/runtime-abi.mjs';
import * as pure from '../../web-runtime/wire2.mjs';
import * as messages from '../../web-runtime/messages.mjs';
const base=process.env.LAKEPORT_CODEC_RUNTIME_FIXTURE ?? '/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/web-codec-runtime/';
let module;
let freshFactory;
if(process.env.LAKEPORT_TEST_CODEC_WASM) {
 const {createRequire}=await import('node:module');
 freshFactory=createRequire(import.meta.url)(process.env.LAKEPORT_TEST_CODEC_WASM);
 module=await freshFactory({noInitialRun:true});
} else {
 const {default:factory}=await import(base+'root-runtime.mjs');
 module=await factory({wasmBinary:fs.readFileSync(base+'current-fixture/dist/web/wasm/app_lp2.wasm')});
}
export function actualCodec(){
 if(!freshFactory) return attachRuntime(module).codec;
 const handle=module._lp_open();
 const fn=Object.fromEntries(['lp_in_cap','lp_public_cap','lp_held_cap','lp_in_buf',...['reset','code','term','handle','data','frame','record','number','text','raw','decode','get','span','ptr','len'].map(n=>'lp_codec_'+n)].map(n=>[n,(...args)=>module['_'+n](handle,...args)]));
 module._lp_reserve(handle,65536,56,0);
 return createCanonicalCodec({fn,heap:()=>module.HEAPU8,reserve:(...args)=>module._lp_reserve(handle,...args)});
}
export const codec=actualCodec();
export const W=Object.freeze({...pure,...pure.createWireCodec(codec)});
export const M=Object.freeze({...messages,...messages.createMessages(codec)});

export function modelAttachRuntime(module, ...args) { if (module?.codec && typeof module.dispatch === "function") return module; const client=attachRuntime(module,...args); client.codec=actualCodec(); return client; }
