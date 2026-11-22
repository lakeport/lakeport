window.captureVariableTokens = async function () {
  const model = await (await fetch('cases.json')).json();
  const rows = [];
  for (const test of model.cases) {
    const parent=document.createElement('div');parent.className='parent';
    const element=document.createElement('div');element.className=test.name;element.textContent='reference';parent.append(element);document.body.append(parent);
    const style=getComputedStyle(element), parentStyle=getComputedStyle(parent);
    const values={};for(const key of ['width','opacity','fontSize','fontWeight','fontStyle','fontFamily','lineHeight','color','content','marginTop','marginRight','marginBottom','marginLeft','paddingTop','paddingRight','paddingBottom','paddingLeft','borderTopWidth','borderRightWidth','borderBottomWidth','borderLeftWidth','borderTopStyle','borderTopColor','backgroundImage','boxShadow'])values[key]=style[key];
    rows.push({name:test.name,values,parent:{width:parentStyle.width,fontSize:parentStyle.fontSize,fontWeight:parentStyle.fontWeight,color:parentStyle.color},specifiedPropertyCount:element.style.length});
    parent.remove();
  }
  return {schema:'lakeport.browser-variable-tokens.v1',scope:'CSSOM resolved/computed values only. Width:auto resolves to browser used width320px here; native AUTO is a specified/computed-stage expectation, not layout proof.',userAgent:navigator.userAgent,devicePixelRatio,viewport:{width:innerWidth,height:innerHeight},gamut:{srgb:matchMedia('(color-gamut:srgb)').matches,p3:matchMedia('(color-gamut:p3)').matches},rows};
};
