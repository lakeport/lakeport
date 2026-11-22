/** Typed element properties. The source wire schema is LakeportWeb/Element/Structural.lean. */
export const ELEMENT_EVENTS = Object.freeze(['click', 'pointerDown', 'pointerMove', 'pointerUp', 'pointerCancel',
  'keyDown', 'keyUp', 'focus', 'blur', 'scroll', 'touchStart', 'touchMove', 'touchEnd', 'touchCancel', 'pan', 'pinch', 'swipe',
  'change', 'submit', 'close',
  'pointerEnter', 'pointerLeave', 'wheel', 'doubleClick', 'contextMenu', 'longPress', 'beforeInput']);
export const SELECTION_DIRECTIONS = Object.freeze(['forward', 'backward', 'none']);
export const BEFORE_INPUT_KINDS = Object.freeze([
  'replaceRange', 'insertText', 'deleteBackward', 'deleteForward',
  'undo', 'redo', 'insertCompositionText', 'deleteByComposition',
]);
export const EVENT_PHASES = Object.freeze(['capture', 'atTarget', 'bubble']);
const SVG_KINDS = new Set(['svg', 'path', 'circle', 'rect', 'line', 'polyline', 'polygon', 'ellipse', 'group', 'defs', 'linearGradient', 'radialGradient', 'clipPath', 'stop']);
const SVG_ATTRS = new Set(['viewBox', 'd', 'cx', 'cy', 'r', 'x', 'y', 'width', 'height', 'rx', 'ry', 'x1', 'y1', 'x2', 'y2', 'points', 'fill', 'stroke', 'strokeWidth', 'strokeLinecap', 'strokeLinejoin', 'fillRule', 'clipRule', 'opacity', 'transform', 'fillOpacity', 'strokeOpacity', 'clipPath', 'id', 'offset', 'stopColor', 'stopOpacity', 'gradientUnits', 'gradientTransform', 'fx', 'fy', 'clipPathUnits']);
const CONTAINERS = [
  'div','span','header','section','main','aside','footer','nav','h1','h2','h3','p',
  'article','ul','ol','li','table','thead','tbody','tfoot','tr','th','td',
  'h4','h5','h6','code','pre','fieldset','legend'
];
const TEXT_TAGS = ['span','h1','h2','h3','p','h4','h5','h6','code','pre'];
export const INPUT_TYPES = Object.freeze(['text','password','email','number','search','tel','url','date','checkbox','radio','range','file']);
export const LINK_TARGETS = Object.freeze(['_self','_blank','_parent','_top']);
const FITS = ['contain','cover','fill','none','scaleDown'];
const EASINGS = ['linear','ease','easeIn','easeOut','easeInOut'];
export const ARIA_ROLES = Object.freeze([
  'banner','complementary','contentinfo','form','main','navigation','region','search',
  'alert','alertdialog','button','checkbox','combobox','dialog','gridcell','link',
  'listbox','menu','menubar','menuitem','menuitemcheckbox','menuitemradio','option','progressbar',
  'radio','radiogroup','scrollbar','searchbox','separator','slider','spinbutton','status',
  'switch','tab','tablist','tabpanel','textbox','timer','tooltip','tree',
  'treegrid','treeitem','article','cell','columnheader','definition','directory','document',
  'feed','figure','group','heading','img','list','listitem','math',
  'none','note','presentation','row','rowgroup','rowheader','table','term',
  'toolbar','log','marquee'
]);
export const ARIA_LIVES = Object.freeze(['off','polite','assertive']);
export const ARIA_CURRENTS = Object.freeze(['false','true','page','step','location','date','time']);
export const ARIA_TRISTATES = Object.freeze(['false','true','mixed']);

function nativeValue(x) {
  const results=new Map(),stack=[[x,false]];
  while(stack.length){const [v,done]=stack.pop();const tag=v[0];
    if(!done&&(tag===4||tag===5)){stack.push([v,true]);for(let i=v[1].length-1;i>=0;i--)stack.push([tag===4?v[1][i]:v[1][i][1],false]);continue;}
    let result;
    switch(tag){case 0:result=null;break;case 1:case 3:result=v[1];break;case 2:result=BigInt(v[1]);break;
      case 4:result=Object.freeze(v[1].map(c=>results.get(c)));break;
      case 5:result=Object.freeze(v[1].map(([k,c])=>Object.freeze([k,results.get(c)])));break;
      default:throw new TypeError('unknown canonical native DTO');}
    results.set(v,result);
  }
  return results.get(x);
}

function decodeA11y(a) {
  if (a === null || a === undefined) return null;
  const fc = a[16];
  return Object.freeze({
    id: a[0] ?? null,
    role: a[1] === null || a[1] === undefined ? null : (ARIA_ROLES[a[1]] ?? null),
    tabIndex: a[2] === null || a[2] === undefined ? null : Number(a[2]),
    ariaLabel: a[3] ?? null,
    ariaLabelledBy: a[4] ?? null,
    ariaDescribedBy: a[5] ?? null,
    ariaExpanded: a[6] ?? null,
    ariaSelected: a[7] ?? null,
    ariaChecked: a[8] === null || a[8] === undefined ? null : (ARIA_TRISTATES[a[8]] ?? null),
    ariaPressed: a[9] === null || a[9] === undefined ? null : (ARIA_TRISTATES[a[9]] ?? null),
    ariaDisabled: a[10] ?? null,
    ariaHidden: a[11] ?? null,
    ariaLive: a[12] === null || a[12] === undefined ? null : (ARIA_LIVES[a[12]] ?? null),
    ariaModal: a[13] ?? null,
    ariaControls: a[14] ?? null,
    ariaCurrent: a[15] === null || a[15] === undefined ? null : (ARIA_CURRENTS[a[15]] ?? null),
    focusCommand: fc === null || fc === undefined ? null : Object.freeze({ kind: fc[0] === 0 ? 'focus' : 'blur', targetId: fc[1] }),
  });
}

function decodePropsExtras(e) {
  if (e === null || e === undefined) return null;
  const policies = Array.isArray(e[0])
    ? Object.freeze(e[0].map((bp) => Object.freeze({
        kind: ELEMENT_EVENTS[bp[0]],
        policy: Object.freeze({
          phase: EVENT_PHASES[bp[1][0]] ?? 'bubble',
          preventDefault: Boolean(bp[1][1]),
          stopPropagation: Boolean(bp[1][2]),
          passive: Boolean(bp[1][3]),
        }),
      })))
    : Object.freeze([]);
  const nr = e[1] === null || e[1] === undefined ? null : Object.freeze({ id: Number(e[1][0]), tag: e[1][1] });
  const lc = e[2] === null || e[2] === undefined ? null : Object.freeze({
    key: e[2][0],
    onMount: e[2][1] === null || e[2][1] === undefined ? null : Number(e[2][1]),
    onUnmount: e[2][2] === null || e[2][2] === undefined ? null : Number(e[2][2]),
  });
  return Object.freeze({ eventPolicies: policies, nodeRef: nr, lifecycle: lc });
}

/** FFI projection only: semantic validation belongs to the canonical C decoder. */
export function decodeElementProps(x) {
  const c=x[0]; let content;
  switch(c[0]) {
    case 0: content={kind:'container',tag:CONTAINERS[c[1]]}; break;
    case 1: content={kind:'button'}; break;
    case 2: {
      const ex = c.length > 5 && c[5] !== null && c[5] !== undefined ? c[5] : null;
      const rt = ex && ex.length > 11 && ex[11] !== null && ex[11] !== undefined ? ex[11] : null;
      content={
        kind:'input', value:c[1], error:c[2], placeholder:c[3], mode:c[4],
        inputType: ex ? (INPUT_TYPES[ex[0]] ?? 'text') : 'text',
        checked: ex ? Boolean(ex[1]) : false,
        indeterminate: ex ? Boolean(ex[2]) : false,
        min: ex ? (ex[3] ?? null) : null,
        max: ex ? (ex[4] ?? null) : null,
        step: ex ? (ex[5] ?? null) : null,
        required: ex ? Boolean(ex[6]) : false,
        readOnly: ex ? Boolean(ex[7]) : false,
        autoComplete: ex ? (ex[8] ?? null) : null,
        name: ex ? (ex[9] ?? null) : null,
        form: ex ? (ex[10] ?? null) : null,
        selectionStart: rt && rt[0] !== null && rt[0] !== undefined ? Number(rt[0]) : null,
        selectionEnd: rt && rt[1] !== null && rt[1] !== undefined ? Number(rt[1]) : null,
        selectionDirection: rt ? (SELECTION_DIRECTIONS[rt[2]] ?? 'none') : 'none',
        setSelectionRange: rt && rt[3] !== null && rt[3] !== undefined ? Object.freeze({
          start: Number(rt[3][0]), end: Number(rt[3][1]), direction: SELECTION_DIRECTIONS[rt[3][2]] ?? 'none',
        }) : null,
        composition: rt && rt[4] !== null && rt[4] !== undefined ? Object.freeze({
          active: Boolean(rt[4][0]), text: rt[4][1], rangeStart: Number(rt[4][2]), rangeEnd: Number(rt[4][3]),
        }) : null,
        historyEnabled: rt ? Boolean(rt[5]) : false,
      };
      break;
    }
    case 3: { const a=c[1]; content={kind:'image',src:a[0],alt:a[1],fit:FITS[a[2]],width:a[3],height:a[4],loading:['eager','lazy'][a[5]],decoding:['auto','sync','async'][a[6]]}; break; }
    case 4: { const a=c[1]; content={kind:'svg',tag:[...SVG_KINDS][a[0]] === 'group' ? 'g' : [...SVG_KINDS][a[0]],attributes:a[1].map(([k,v])=>[SVG_ATTRIBUTE_NAMES[k],v])}; break; }
    case 5: content={kind:'nativeView',viewType:c[1][0],properties:Object.freeze(c[1][1].map(([k,v])=>Object.freeze([k,nativeValue(v)])))}; break;
    case 6: content={kind:'text',tag:TEXT_TAGS[c[1]],value:c[2]}; break;
    case 7: { const a=c[1]; content={kind:'link',href:a[0],target:LINK_TARGETS[a[1]]??'_self',rel:a[2]??null}; break; }
    case 8: { const a=c[1]; content={kind:'select',value:a[0],name:a[1]??null,multiple:Boolean(a[2]),required:Boolean(a[3]),form:a[4]??null,error:a[5]??null}; break; }
    case 9: { const a=c[1]; content={kind:'option',value:a[0],selected:Boolean(a[1]),disabled:Boolean(a[2])}; break; }
    case 10: { const a=c[1]; content={kind:'optgroup',label:a[0],disabled:Boolean(a[1])}; break; }
    case 11: { const a=c[1]; content={kind:'label',htmlFor:a[0]??null}; break; }
    case 12: { const a=c[1]; content={kind:'form',noValidate:Boolean(a[0]),valid:a[1]===null||a[1]===undefined?null:Boolean(a[1])}; break; }
    case 13: { const a=c[1]; content={kind:'dialog',isOpen:Boolean(a[0]),modal:Boolean(a[1])}; break; }
    case 14: content={kind:'hr'}; break;
    default: throw new TypeError('unknown canonical content DTO');
  }
  const router = x[4] === null || x[4] === undefined ? null : Object.freeze({
    url: x[4][0],
    canGoBack: Boolean(x[4][1]),
    title: x[4].length > 2 ? (x[4][2] ?? null) : null,
  });
  const extras = x.length > 10 ? decodePropsExtras(x[10]) : null;
  return Object.freeze({
    content: Object.freeze(content),
    label: x[1],
    enabled: x[2],
    events: Object.freeze(x[3].map(k=>ELEMENT_EVENTS[k])),
    router,
    flip: x[5]===null?null:Object.freeze({identity:x[5][0],durationMs:Number(x[5][1]),easing:EASINGS[x[5][2]]}),
    presentation: Object.freeze({className:x[6][0],vars:x[6][1],attrs:x[6][2]}),
    draggable: x[7],
    dropZone: x[8],
    a11y: x.length > 9 ? decodeA11y(x[9]) : null,
    eventPolicies: extras ? extras.eventPolicies : Object.freeze([]),
    nodeRef: extras ? extras.nodeRef : null,
    lifecycle: extras ? extras.lifecycle : null,
    wire: x,
  });
}
export function semanticMountKey(p) { const c=p.content; return JSON.stringify([c.kind,c.tag??null,c.mode??null,c.viewType??null]); }
export function elementAllowsChildren(props) { return !['input', 'image', 'text', 'hr'].includes(props.content.kind); }
export function elementNodeFields(props) { return { props, label: props.label, enabled: props.enabled,
  value: props.content.kind === 'input' || props.content.kind === 'select' ? props.content.value : '',
  error: props.content.kind === 'input' || props.content.kind === 'select' ? props.content.error : null }; }

export const SVG_ATTRIBUTE_NAMES = Object.freeze([...SVG_ATTRS]);
export function svgAttributeName(name) {
  return ['viewBox','gradientUnits','gradientTransform','clipPathUnits'].includes(name) ? name : name.replace(/[A-Z]/g, c => '-'+c.toLowerCase());
}
const T={unit:{tag:'unit'},none:{tag:'none'},some:a=>({tag:'some',a}),string:s=>({tag:'string',s}),nat:n=>{const value=BigInt(n);if(value<0n)throw new RangeError('negative natural');return {tag:'nat',n:value};},int:i=>({tag:'int',i:BigInt(i)}),bool:value=>({tag:'bool',value}),pair:(a,b)=>({tag:'pair',a,b}),ctor:(id,ctorTag,a)=>({tag:'ctor',id,ctorTag,a})};
const record = xs=>xs.reduceRight((b,a)=>T.pair(a,b),T.unit);
export function balancedSequence(xs) {
  const go=(lo,hi)=> hi===lo?T.ctor(1,0,T.unit):hi-lo===1?T.ctor(1,1,xs[lo]):T.ctor(1,2,T.pair(go(lo,lo+Math.floor((hi-lo)/2)),go(lo+Math.floor((hi-lo)/2),hi)));
  return go(0,xs.length);
}
const modifiersTerm=m=>record([T.bool(Boolean(m?.shift)),T.bool(Boolean(m?.control)),T.bool(Boolean(m?.alt)),T.bool(Boolean(m?.meta))]);
const pointerTerm=p=>record([T.nat(p.pointerId),T.int(p.x),T.int(p.y),T.nat(p.buttons),T.nat(p.pressure),modifiersTerm(p.modifiers)]);
const optNatTerm=v=>v===null||v===undefined?T.none:T.some(T.nat(v));
const optCompositionTerm=c=>c===null||c===undefined?T.none:T.some(record([T.bool(Boolean(c.active)),T.string(String(c.text??'')),T.nat(c.rangeStart??0),T.nat(c.rangeEnd??0)]));
const POINTER_EVENT_KINDS = new Set(['pointerDown','pointerMove','pointerUp','pointerCancel','pointerEnter','pointerLeave','doubleClick','contextMenu','longPress']);
export function elementEventToTerm({kind,data}) {
 const index=ELEMENT_EVENTS.indexOf(kind); if(index<0) throw new TypeError('unknown event'); let payload;
 if(['click','focus','blur','submit','close'].includes(kind)) payload=T.unit;
 else if(kind==='change') payload=T.string(String(data ?? ''));
 else if(POINTER_EVENT_KINDS.has(kind)) payload=pointerTerm(data);
 else if(kind==='wheel') payload=record([T.int(data.x),T.int(data.y),T.int(data.deltaX),T.int(data.deltaY),T.int(data.deltaZ??0),T.nat(data.deltaMode??0),modifiersTerm(data.modifiers)]);
 else if(kind==='beforeInput') {
   const bk = typeof data.kind === 'number' ? data.kind : BEFORE_INPUT_KINDS.indexOf(data.kind);
   if (bk < 0 || bk >= BEFORE_INPUT_KINDS.length) throw new TypeError('unknown beforeInput kind');
   payload=record([T.nat(bk),T.string(String(data.text??'')),optNatTerm(data.rangeStart),optNatTerm(data.rangeEnd),optCompositionTerm(data.composition),T.bool(Boolean(data.isComposing))]);
 }
 else if(kind==='keyDown'||kind==='keyUp') payload=record([T.string(data.key),T.string(data.code),T.bool(data.repeat),modifiersTerm(data.modifiers)]);
 else if(kind==='scroll') payload=record([T.int(data.x),T.int(data.y),T.int(data.deltaX),T.int(data.deltaY)]);
 else if(kind.startsWith('touch')) payload=balancedSequence(data.map(pointerTerm));
 else payload=record([T.int(data.x),T.int(data.y),T.int(data.deltaX),T.int(data.deltaY),T.nat(data.scale)]);
 return T.ctor(2,index,payload);
}
