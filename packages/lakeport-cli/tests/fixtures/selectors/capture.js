(function captureSelectorReference(fixture) {
  const host=document.createElement('div');host.id='oracle-host';
  const elements=new Map(),ordered=[];
  for(const node of fixture.nodes) {
    let el;
    if(node.tag==='#text') el=document.createTextNode(node.text);
    else {
      el=document.createElement(node.tag);el.id=node.name;el.className=node.classes.join(' ');
      for(const [name,value] of Object.entries(node.data)) el.setAttribute('data-'+name,value);
      for(const [name,value] of Object.entries(node.attributes)) el.setAttribute(name,value);
      ordered.push([node,el]);
    }
    elements.set(node.id,el);
    (node.parent===null?host:elements.get(node.parent)).append(el);
  }
  const style=document.createElement('style');style.textContent=fixture.stylesheet;
  document.body.replaceChildren(style,host);
  const queries=fixture.selectors.map(selector=>{
    let matches=null,error=null;
    try { matches=ordered.filter(([,el])=>el.matches(selector)).map(([node])=>node.name); }
    catch(e) { error={name:e.name,message:e.message}; }
    return {selector,cssSupportsSelector:CSS.supports('selector('+selector+')'),matches,error};
  });
  const properties=['--where-specificity','--is-specificity','--not-specificity','--has-specificity'];
  const computed=ordered.map(([node,el])=>{
    const cs=getComputedStyle(el),before=getComputedStyle(el,'::before');
    return {node:node.name,properties:Object.fromEntries(properties.map(p=>[p,cs.getPropertyValue(p).trim()])),
      before:{content:before.content,color:before.color}};
  });
  return {schema:'lakeport.selector-browser-reference/1',
    scope:'Element.matches plus computed CSS custom properties and pseudo styles; not glyph or application parity',
    userAgent:navigator.userAgent,devicePixelRatio,viewport:{width:innerWidth,height:innerHeight},
    queries,computed};
})(globalThis.__lakeportSelectorFixture)
