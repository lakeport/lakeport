/** Test authoring only: complete numeric DTO -> current structural wire encoder.
 * Validation/decoding and all canonical transitions are performed by C. */
import { W as W } from './actual-codec.mjs';
import {
  balancedSequence,
  ARIA_ROLES,
  ARIA_LIVES,
  ARIA_CURRENTS,
  ARIA_TRISTATES,
  INPUT_TYPES,
  LINK_TARGETS,
  ELEMENT_EVENTS,
} from '../../web-runtime/element.mjs';
const T=W.Term;
const record=xs=>xs.reduceRight((b,a)=>T.pair(a,b),T.unit);
const option=(v,f)=>v===null||v===undefined?T.none:T.some(f(v));
const seq=(xs,f)=>balancedSequence(xs.map(f));
const strings=xs=>seq(xs,([k,v])=>T.pair(T.string(k),T.string(v)));
const enumIdx=(arr,v)=>typeof v==='number'?v:arr.indexOf(v);
function native(v){const [tag,x]=v;return T.ctor(0,tag,tag===0?T.unit:record([tag===1?T.bool(x):tag===2?T.int(BigInt(x)):tag===3?T.string(x):tag===4?seq(x,native):seq(x,([k,v])=>T.pair(T.string(k),native(v)))]));}
function encodeInputExtras(ex){
  if(!ex) return T.none;
  const e=Array.isArray(ex)?{inputType:ex[0],checked:ex[1],indeterminate:ex[2],min:ex[3],max:ex[4],step:ex[5],required:ex[6],readOnly:ex[7],autoComplete:ex[8],name:ex[9],form:ex[10]}:ex;
  const t=e.inputType!==undefined?enumIdx(INPUT_TYPES,e.inputType):0;
  const checked=Boolean(e.checked), indet=Boolean(e.indeterminate), req=Boolean(e.required), ro=Boolean(e.readOnly);
  const min=e.min??null, max=e.max??null, step=e.step??null, ac=e.autoComplete??null, name=e.name??null, form=e.form??null;
  if(t===0&&!checked&&!indet&&min===null&&max===null&&step===null&&!req&&!ro&&ac===null&&name===null&&form===null) return T.none;
  return T.some(record([T.nat(t),T.bool(checked),T.bool(indet),option(min,T.string),option(max,T.string),option(step,T.string),T.bool(req),T.bool(ro),option(ac,T.string),option(name,T.string),option(form,T.string)]));
}
function encodeFocusCmd(fc){
  if(!fc) return T.none;
  return T.some(T.ctor(6,fc.kind==='blur'?1:0,T.string(fc.id)));
}
function encodeA11y(a){
  if(!a) return T.none;
  const role=a.role!==undefined&&a.role!==null?enumIdx(ARIA_ROLES,a.role):null;
  const live=a.ariaLive!==undefined&&a.ariaLive!==null?enumIdx(ARIA_LIVES,a.ariaLive):null;
  const cur=a.ariaCurrent!==undefined&&a.ariaCurrent!==null?enumIdx(ARIA_CURRENTS,a.ariaCurrent):null;
  const chk=a.ariaChecked!==undefined&&a.ariaChecked!==null?enumIdx(ARIA_TRISTATES,a.ariaChecked):null;
  const prs=a.ariaPressed!==undefined&&a.ariaPressed!==null?enumIdx(ARIA_TRISTATES,a.ariaPressed):null;
  const vals=[
    option(a.id??null,T.string),
    option(role,T.nat),
    option(a.tabIndex??null,v=>T.int(BigInt(v))),
    option(a.ariaLabel??null,T.string),
    option(a.ariaLabelledBy??null,T.string),
    option(a.ariaDescribedBy??null,T.string),
    option(a.ariaExpanded??null,T.bool),
    option(a.ariaSelected??null,T.bool),
    option(chk,T.nat),
    option(prs,T.nat),
    option(a.ariaDisabled??null,T.bool),
    option(a.ariaHidden??null,T.bool),
    option(live,T.nat),
    option(a.ariaModal??null,T.bool),
    option(a.ariaControls??null,T.string),
    option(cur,T.nat),
    encodeFocusCmd(a.focusCommand??null),
  ];
  if(vals.every(v=>v.tag==='none')) return T.none;
  return T.some(record(vals));
}
export function propsTerm(p){const c=p[0];let content;
 switch(c[0]){
 case 0:content=T.nat(c[1]);break;case 1:content=T.unit;break;
 case 2:content=record([T.string(c[1]),T.unit,option(c[2],T.string),T.string(c[3]),T.nat(c[4]),encodeInputExtras(c[5]??null)]);break;
 case 3:{const x=c[1];content=record([T.string(x[0]),T.string(x[1]),T.nat(x[2]),option(x[3],T.string),option(x[4],T.string),T.nat(x[5]),T.nat(x[6])]);break;}
 case 4:content=record([T.nat(c[1][0]),seq(c[1][1],([k,v])=>T.pair(T.nat(k),T.string(v)))]);break;
 case 5:content=record([T.string(c[1][0]),seq(c[1][1],([k,v])=>T.pair(T.string(k),native(v)))]);break;
 case 6:content=T.pair(T.nat(c[1]),T.string(c[2]));break;
 case 7:{const x=c[1];content=record([T.string(x[0]),T.nat(enumIdx(LINK_TARGETS,x[1]??0)),option(x[2]??null,T.string)]);break;}
 case 8:{const x=c[1];content=record([T.string(x[0]??''),option(x[1]??null,T.string),T.bool(Boolean(x[2])),T.bool(Boolean(x[3])),option(x[4]??null,T.string),option(x[5]??null,T.string)]);break;}
 case 9:{const x=c[1];content=record([T.string(x[0]??''),T.bool(Boolean(x[1])),T.bool(Boolean(x[2]))]);break;}
 case 10:{const x=c[1];content=record([T.string(x[0]??''),T.bool(Boolean(x[1]))]);break;}
 case 11:{const x=c[1];content=record([option(Array.isArray(x)?x[0]:x,T.string)]);break;}
 case 12:{const x=c[1];content=record([T.bool(Boolean(x[0])),option(x[1]??null,T.bool)]);break;}
 case 13:{const x=c[1];content=record([T.bool(Boolean(x[0])),T.bool(Boolean(x[1]))]);break;}
 case 14:content=T.unit;break;
 default:throw Error('invalid fixture content');}
 return T.ctor(4,0,record([T.ctor(3,c[0],content),T.string(p[1]),T.bool(p[2]),seq(p[3],k=>record([T.nat(k),T.unit])),option(p[4],x=>record([T.string(x[0]),T.bool(x[1]),option(x.length>2?x[2]:null,T.string)])),option(p[5],x=>record([T.string(x[0]),T.nat(BigInt(x[1])),T.nat(x[2])])),record([T.string(p[6][0]),strings(p[6][1]),strings(p[6][2])]),option(p[7],T.nat),option(p[8],T.nat),encodeA11y(p[9]??null)]));
}
export function opRecord(op){
 const tag=W.TAG[op.type],numbers=[op.id],texts=[];let payload=null;
 switch(op.type){
 case 'createElement':payload=propsTerm(op.props.wire??op.props);break;
 case 'setElement':payload=T.pair(propsTerm(op.props.wire??op.props),T.ctor(5,op.valueWrite[0],op.valueWrite[0]?T.string(op.valueWrite[1]):T.unit));break;
 case 'remove':break;
 case 'createText':case 'setText':texts.push(op.value);break;
 case 'place':numbers.push(+(op.parent!==null),op.parent??0,op.index);break;
 default:throw Error('unsupported fixture op '+op.type);}
 return {tag,numbers,texts,payload};
}
export function frame(ops,seq=0,generation=seq+1){return W.encodeRawFrame({schemaVersion:3,records:[{tag:W.TAG.header,numbers:[1,0,42,1,1,generation,generation,seq+1,1,0,1,generation,0,0,0,0,1,0],texts:[]},...ops.map(opRecord)]});}
/** Empty held batch still binds a committed frame to its presentation clock. */
export function emptyHeld(seq=0,generation=seq+1){return W.encodeRawFrame({schemaVersion:3,records:[{tag:W.TAG.snapshotHeader,numbers:[42,1,1,seq,generation,generation,0,0,0],texts:[]}]});}
export const dto=(content,{label='',enabled=true,events=[],router=null,flip=null,presentation=['',[],[]],draggable=null,dropZone=null,a11y=null}={})=>[content,label,enabled,events,router,flip,presentation,draggable,dropZone,a11y];
/** Named authoring convenience, never consumes wire bytes. */
export function svgContent(kind,attrs){const kinds=['svg','path','circle','rect','line','polyline','polygon','ellipse','group','defs','linearGradient','radialGradient','clipPath','stop'];const names=['viewBox','d','cx','cy','r','x','y','width','height','rx','ry','x1','y1','x2','y2','points','fill','stroke','strokeWidth','strokeLinecap','strokeLinejoin','fillRule','clipRule','opacity','transform','fillOpacity','strokeOpacity','clipPath','id','offset','stopColor','stopOpacity','gradientUnits','gradientTransform','fx','fy','clipPathUnits'];return [4,[kinds.indexOf(kind),attrs.map(([k,v])=>[names.indexOf(k),v])]];}
export function fixtureRequest(bytes){
  const raw=W.decodeRawFrame(bytes),r=raw.records[0];
  if(r.tag!==W.TAG.elementCapture) return W.decodeRequest2(bytes);
  if(r.payload.id!==2) throw Error('invalid elementCapture payload family');
  const kind=ELEMENT_EVENTS[r.payload.ctorTag];
  if(!kind) throw Error(`unknown elementCapture event tag ${r.payload.ctorTag}`);
  let data=null;
  if(r.payload.a.tag==='string') data=r.payload.a.value;
  else if(r.payload.a.tag==='pair'&&r.payload.a.a.tag==='string'){
    const k=r.payload.a.a.value, c=r.payload.a.b.a.value, rep=r.payload.a.b.b.a.value;
    data={key:k,code:c,repeat:rep};
  }
  const n=r.numbers;
  return {epoch:{owner:n[0],lifetime:n[1],reload:n[2]},transportSeq:n[3],payload:{type:'elementCapture',serial:n[6],capturedGen:n[5],event:{kind,data}}};
}
