(function captureVariants(input) {
  function tree(scenario) {
    const host=document.createElement('div'), nodes=new Map(), ordered=[];
    for(const n of input.tree.nodes) {
      let el;
      if(n.tag==='#text') el=document.createTextNode(n.text);
      else {
        el=document.createElement(n.tag);el.id=n.name;el.className=n.classes.join(' ');
        for(const[k,v]of Object.entries(n.data))el.setAttribute('data-'+k,v);
        for(const[k,v]of Object.entries(n.attributes))el.setAttribute(k,v);
        if(n.name===scenario.target) {
          el.classList.add('comparison-target',scenario.candidate,...(scenario.addClasses||[]));
          for(const[k,v]of Object.entries(scenario.targetData||{}))el.setAttribute('data-'+k,v);
        }
        if(n.name==='root' && scenario.rootTheme)el.setAttribute('data-theme',scenario.rootTheme);
        ordered.push([n,el]);
      }
      nodes.set(n.id,el);(n.parent===null?host:nodes.get(n.parent)).append(el);
    }
    return {host,ordered};
  }
  const output={schema:'lakeport.tailwind-selector-variants-browser/1',
    scope:'Real Tailwind CSS with controlled base declarations; computed property values, not glyph/geometry/application parity',
    userAgent:navigator.userAgent,devicePixelRatio,
    media:{hoverHover:matchMedia('(hover:hover)').matches,print:matchMedia('print').matches},
    modes:{}};
  for(const[mode,css]of Object.entries(input.css)) {
    const cases=[];
    for(const scenario of input.scenarios) {
      const {host,ordered}=tree(scenario),style=document.createElement('style');
      style.textContent=css;document.body.replaceChildren(style,host);
      const target=ordered.find(([n])=>n.name===scenario.target)[1],cs=getComputedStyle(target);
      const value=cs.getPropertyValue(scenario.property).trim();
      let rgba=null,numeric=null;
      if(scenario.property==='color'||scenario.property==='background-color') {
        const canvas=document.createElement('canvas');canvas.width=canvas.height=1;
        canvas.style.color=cs.color;document.body.append(canvas);
        const context=canvas.getContext('2d',{colorSpace:'srgb',willReadFrequently:true});
        context.fillStyle=value;context.fillRect(0,0,1,1);
        rgba=Array.from(context.getImageData(0,0,1,1,{colorSpace:'srgb'}).data);canvas.remove();
      } else numeric=parseFloat(value);
      const states=Object.fromEntries(ordered.map(([n,el])=>[n.id,
        (el.matches(':hover')?1:0)|(el.matches(':focus')?2:0)|
        (el.matches(':active')?4:0)|(el.matches(':disabled')?8:0)]));
      cases.push({id:scenario.id,candidate:scenario.candidate,target:scenario.target,
        property:scenario.property,computed:value,rgba,numeric,pseudoStates:states});
    }
    output.modes[mode]=cases;
  }
  return output;
})(globalThis.__lakeportVariants)
