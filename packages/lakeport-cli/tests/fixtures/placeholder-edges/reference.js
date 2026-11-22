window.collectPlaceholderEdgeReference = function () {
  const canvas=document.createElement('canvas'); canvas.width=canvas.height=1;
  const ctx=canvas.getContext('2d',{colorSpace:'srgb',willReadFrequently:true});
  if(!ctx) throw new Error('sRGB Canvas unavailable');
  const rows=[];
  function sample(element,name) {
    const p=getComputedStyle(element,'::placeholder'), o=getComputedStyle(element);
    ctx.clearRect(0,0,1,1);ctx.globalAlpha=1;ctx.fillStyle='#ff00ff';ctx.fillStyle=p.color;ctx.fillRect(0,0,1,1);
    const rgba=[...ctx.getImageData(0,0,1,1,{colorSpace:'srgb'}).data];
    ctx.clearRect(0,0,1,1);ctx.globalAlpha=Number(p.opacity);ctx.fillRect(0,0,1,1);
    rows.push({name,tag:element.tagName.toLowerCase(),className:element.className,
      focused:element===document.activeElement,placeholder:element.placeholder,value:element.value,
      computedColor:p.color,pseudoOpacity:p.opacity,ownerColor:o.color,
      pseudoHint:p.getPropertyValue('--hint').trim(),ownerHint:o.getPropertyValue('--hint').trim(),
      pseudoBad:p.getPropertyValue('--bad').trim(),fontWeight:p.fontWeight,fontStyle:p.fontStyle,letterSpacing:p.letterSpacing,
      rgba,effectiveRgba:[...ctx.getImageData(0,0,1,1,{colorSpace:'srgb'}).data]});
  }
  if(window.referenceMode==='native-fixture') {
    const hint=document.querySelector('.parent > .hint');
    hint.blur();sample(hint,'hint-unfocused');hint.focus();sample(hint,'hint-focused');hint.blur();
    hint.style.setProperty('--hint','red');sample(hint,'hint-inline-noninheriting');
    hint.focus();sample(hint,'hint-inline-focused');hint.blur();
    sample(document.querySelector('#plain'),'plain-input');sample(document.querySelector('textarea'),'textarea');
  } else {
    const cases=['absent','inherit','current','missing','wrong','prior-missing','prior-wrong','prior-literal','literal-only','missing-fallback','wrong-fallback'];
    for(const tag of ['input','textarea']) for(const name of cases) {
      const element=document.createElement(tag);element.className=name;element.placeholder='Search';document.body.append(element);
      sample(element,name);element.remove();
    }
  }
  return {schema:'lakeport.browser-placeholder-edges.v1',mode:window.referenceMode,
    scope:'Computed placeholder values and 1px Canvas sRGB conversion only; not glyph/native painter parity.',
    userAgent:navigator.userAgent,devicePixelRatio,viewport:{width:innerWidth,height:innerHeight},
    printMedia:matchMedia('print').matches,colorScheme:matchMedia('(prefers-color-scheme: dark)').matches?'dark':'light',
    gamut:{srgb:matchMedia('(color-gamut:srgb)').matches,p3:matchMedia('(color-gamut:p3)').matches},canvas:ctx.getContextAttributes(),
    rootPalette:getComputedStyle(document.documentElement).getPropertyValue('--palette').trim(),rows};
};
