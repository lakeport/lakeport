package dev.lakeport.runtime;
import dev.lakeport.runtime.css.*;
import java.util.*;
import java.nio.charset.StandardCharsets;

/** Shared independent wire corpus plus Chromium Element.matches oracle; all host attrs explicit. */
public final class SelectorPredicateSuite {
    private SelectorPredicateSuite() {}
    @SuppressWarnings("unchecked")
    public static TestSupport run(String fixtureDir)throws Exception {
        TestSupport t=new TestSupport("selector-predicates");
        Map<String,Object> corpus=(Map<String,Object>)TestSupport.parseJson(new String(TestSupport.read(fixtureDir+"/manual-native-wire.json"),StandardCharsets.UTF_8));
        for(Object raw:(List<Object>)corpus.get("cases")){
            Map<String,Object> c=(Map<String,Object>)raw;String name=(String)c.get("name");byte[] bytes=Base64.getDecoder().decode((String)c.get("base64"));boolean valid=(Boolean)c.get("valid");
            try{LpCssStylesheet.parse(bytes);t.check("wire "+name,valid);}catch(LpCssStylesheet.FormatException ex){t.check("wire "+name,!valid);}
            if(name.equals("truncation-subject"))for(int n=0;n<bytes.length;n++){
                try{LpCssStylesheet.parse(Arrays.copyOf(bytes,n));t.check("recursive truncation "+n,false);}catch(LpCssStylesheet.FormatException ex){t.check("recursive truncation "+n,true);}
            }
        }
        context(t);oracle(t,fixtureDir,null);adapter(t);return t;
    }
    static final class Node implements StyledNode {
        int tag=TagKind.DIV,state;String name="";Node parent,origin;boolean complete;
        final List<String[]> vars=new ArrayList<String[]>();
        final List<Node> children=new ArrayList<Node>();final List<String> classes=new ArrayList<String>();final Map<String,String> data=new LinkedHashMap<String,String>(),standard=new LinkedHashMap<String,String>();
        Node child(Node n){n.parent=this;children.add(n);return n;}
        public int tagKind(){return tag;}public StyledNode styleParent(){return parent;}public StyledNode selectorOrigin(){return origin==null?this:origin;}
        public List<Node> styleChildren(){return children;}public int pseudoState(){return state;}public boolean hasClass(String s){return classes.contains(s);}public List<String> classList(){return classes;}
        public String dataAttr(String s){String v=null;for(Map.Entry<String,String> e:data.entrySet())if(CssSelector.asciiLower(e.getKey()).equals(CssSelector.asciiLower(s)))v=e.getValue();return v;}
        public AttributeValue standardAttribute(String s){if(!complete)return AttributeValue.unknown();for(Map.Entry<String,String> e:standard.entrySet())if(CssSelector.asciiLower(e.getKey()).equals(CssSelector.asciiLower(s)))return AttributeValue.present(e.getValue());return AttributeValue.absent();}
        public List<String[]> inlineCustomProperties(){return vars;}
    }
    static void context(TestSupport t){
        Node parent=new Node(),n=new Node();n.parent=parent;n.classes.add("a");
        String[] selectors={":not(:is())",":not(:where())",":not([aria-expanded])",":is([aria-expanded],.a)",":is(.a,[aria-expanded])",":not(:first-child)",":is(:first-child,.a)",":is(.a,:first-child)",":not(.missing:first-child)",":not(.missing[hidden])",":not(:has(+ .a))"};
        CssSupports.Truth[] expected={CssSupports.Truth.TRUE,CssSupports.Truth.TRUE,CssSupports.Truth.UNKNOWN,CssSupports.Truth.TRUE,CssSupports.Truth.TRUE,CssSupports.Truth.UNKNOWN,CssSupports.Truth.TRUE,CssSupports.Truth.TRUE,CssSupports.Truth.TRUE,CssSupports.Truth.TRUE,CssSupports.Truth.UNKNOWN};
        for(int i=0;i<selectors.length;i++){LpCssStylesheet sheet=LpCssStylesheet.compileCss(selectors[i]+"{--x:yes}");t.eq("context retained "+selectors[i],1,sheet.rules.size());if(!sheet.rules.isEmpty())t.eq("tri context "+selectors[i],expected[i],CssCascadeResolver.matchTruth(sheet.rules.get(0),n));}
        Node child=n.child(new Node());child.classes.add("a");
        for(String selector:new String[]{":has(>[hidden],>.a)",":has(>.a,>[hidden])"})t.eq("relative true dominates unknown "+selector,CssSupports.Truth.TRUE,CssCascadeResolver.matchTruth(LpCssStylesheet.compileCss(selector+"{--x:yes}").rules.get(0),n));
        for(String selector:new String[]{":not(:has(>[hidden]))",":not(:where([hidden]))"})t.eq("nested unknown not admitted "+selector,CssSupports.Truth.UNKNOWN,CssCascadeResolver.matchTruth(LpCssStylesheet.compileCss(selector+"{--x:yes}").rules.get(0),n));
        CssCascadeResolver resolver=new CssCascadeResolver(LpCssStylesheet.compileCss(":not([hidden]){color:red}"));
        t.eq("unknown absent from diagnostics rules",0,resolver.matchedRules(n,new ViewportContext(640,640,1,false)).size());t.check("unknown standard context inventoried",resolver.unavailableSelectorContexts().contains("standard attribute: hidden"));
        n.complete=true;t.check("known absence admits NOT",CssCascadeResolver.matches(resolver.stylesheet().rules.get(0),n));
        n.standard.put("hidden","");t.check("known present rejects NOT",!CssCascadeResolver.matches(resolver.stylesheet().rules.get(0),n));
        for(String invalid:new String[]{":is(:checked,.a)",":where(article,.a)",":is([data-x=\"\\61\"],.a)",":has(:has(.a))",":has(:is(:has(.a)))",":not()",":has(>.a,)"})t.eq("invalid text predicate gated "+invalid,0,LpCssStylesheet.compileCss(invalid+"{color:red}").rules.size());
        Node partial=new Node();partial.children.add(null);
        for(String query:new String[]{":not(:has(.a))",":has(.a)"})t.eq("missing child slot is unknown "+query,CssSupports.Truth.UNKNOWN,CssCascadeResolver.matchTruth(LpCssStylesheet.compileCss(query+"{--x:yes}").rules.get(0),partial));
        Node present=partial.child(new Node());present.classes.add("a");
        t.eq("known relative match dominates missing slot",CssSupports.Truth.TRUE,CssCascadeResolver.matchTruth(LpCssStylesheet.compileCss(":has(>.a){--x:yes}").rules.get(0),partial));
        for(String query:new String[]{":not(:first-child)",":not(.a + .a)",":not(:has(+.a))"})t.eq("missing sibling slot unknown "+query,CssSupports.Truth.UNKNOWN,CssCascadeResolver.matchTruth(LpCssStylesheet.compileCss(query+"{--x:yes}").rules.get(0),present));
        Node cyclic=new Node();cyclic.classes.add("a");cyclic.parent=cyclic;cyclic.children.add(cyclic);cyclic.children.add(cyclic);
        for(String query:new String[]{":is(:has(.never),.a)",":is(.a,:has(.never))"})t.eq("budgeted unavailable branch order "+query,CssSupports.Truth.TRUE,CssCascadeResolver.matchTruth(LpCssStylesheet.compileCss(query+"{--x:yes}").rules.get(0),cyclic));
        Node orphan=new Node();orphan.state=StyledNode.BEFORE;
        LpCssStylesheet ps=LpCssStylesheet.compileCss(":not(.a)::before{color:red}");t.eq("missing pseudo origin stays unknown",CssSupports.Truth.UNKNOWN,CssCascadeResolver.matchTruth(ps.rules.get(0),orphan));
    }
    static ComputedStyle style(CssCascadeResolver r,Node n){return r.compute(n,n.parent==null?null:style(r,n.parent),new ViewportContext(1280,800,1,false));}
    @SuppressWarnings("unchecked")
    static void oracle(TestSupport t,String dir,String emitted)throws Exception {
        Map<String,Object> input=(Map<String,Object>)TestSupport.parseJson(new String(TestSupport.read(dir+"/cases.json"),StandardCharsets.UTF_8));
        Map<String,Object> reference=(Map<String,Object>)TestSupport.parseJson(new String(TestSupport.read(dir+"/expected-chromium156.json"),StandardCharsets.UTF_8));
        Map<Integer,Node> byId=new LinkedHashMap<Integer,Node>();Map<String,Node> byName=new LinkedHashMap<String,Node>();List<Node> elements=new ArrayList<Node>();Node host=new Node();
        for(Object raw:(List<Object>)input.get("nodes")){
            Map<String,Object> v=(Map<String,Object>)raw;Node n=new Node();String tag=(String)v.get("tag");n.tag=tag.equals("#text")?TagKind.RAW_TEXT:TagKind.fromName(tag);n.name=(String)v.get("name");n.complete=true;
            Number id=(Number)v.get("id"),parent=(Number)v.get("parent");(parent==null?host:byId.get(parent.intValue())).child(n);byId.put(id.intValue(),n);byName.put(n.name,n);
            if(n.tag!=TagKind.RAW_TEXT){elements.add(n);n.classes.addAll((List<String>)v.get("classes"));n.data.putAll((Map<String,String>)v.get("data"));n.standard.putAll((Map<String,String>)v.get("attributes"));n.standard.put("id",n.name);if(Boolean.FALSE.equals(v.get("enabled")))n.state|=StyledNode.DISABLED;}
        }
        if(emitted!=null) {
            CssCascadeResolver binary=new CssCascadeResolver(LpCssStylesheet.parse(TestSupport.read(emitted)));
            t.eq("actual emitted reference73 rules",73,binary.stylesheet().rules.size());t.eq("actual emitted flag61",61,binary.stylesheet().flags);
            List<Object> queries=(List<Object>)reference.get("queries");
            for(Node n:elements){ComputedStyle cs=style(binary,n);for(int i=0;i<queries.size();i++){
                Map<String,Object> q=(Map<String,Object>)queries.get(i);boolean expected=q.get("error")==null?((List<String>)q.get("matches")).contains(n.name):((String)q.get("selector")).contains(" s]") && n.name.equals("anchor");
                t.eq("actual wire marker "+n.name+" case"+i,expected?"yes":null,cs.custom.get("--case-"+i));
            }}
            for(Object raw:(List<Object>)reference.get("computed")){
                Map<String,Object> v=(Map<String,Object>)raw;Node n=byName.get(v.get("node"));ComputedStyle cs=style(binary,n);
                for(Map.Entry<String,String> e:((Map<String,String>)v.get("properties")).entrySet())t.eq("actual wire specificity "+n.name+e.getKey(),e.getValue(),cs.custom.get(e.getKey())==null?"":cs.custom.get(e.getKey()));
                if(n.name.equals("enabled") || n.name.equals("disabled")){Node pseudo=new Node();pseudo.origin=n;pseudo.parent=n;pseudo.tag=n.tag;pseudo.classes.addAll(n.classes);pseudo.state=StyledNode.BEFORE;t.color("actual wire originating before "+n.name,n.name.equals("enabled")?0xff00aa00:0xffaa0000,binary.compute(pseudo,cs,new ViewportContext(1280,800,1,false)).color);}
            }
            Node doc=new Node();doc.tag=TagKind.DOCUMENT;doc.complete=true;Node hintInput=doc.child(new Node());hintInput.tag=TagKind.INPUT;hintInput.classes.add("absent");hintInput.complete=true;hintInput.vars.add(new String[]{"--oracle-paint","red"});
            ViewportContext hover=new ViewportContext(1280,800,1,false,1,true);ComputedStyle owner=binary.compute(hintInput,binary.compute(doc,null,hover),hover),hint=binary.computePlaceholder(hintInput,owner,hover);
            t.color("all extension placeholder registered initial",0xff00aa00,hint.color);t.eq("noninherit paint var resets","#00aa00",hint.custom.get("--oracle-paint"));t.check("all extension hint author specified",hint.placeholderColorSpecified);
            Node partial=new Node();partial.classes.add("probe");t.check("real unavailable standard attr does not enable marker",!"yes".equals(binary.compute(partial,null,hover).custom.get("--case-20")));
            return;
        }
        int compared=0,invalid=0,nativeS=0;
        for(Object raw:(List<Object>)reference.get("queries")){
            Map<String,Object> v=(Map<String,Object>)raw;String selector=(String)v.get("selector");LpCssStylesheet sheet=LpCssStylesheet.compileCss(selector+"{--hit:yes}");
            if(v.get("error")!=null){if(selector.contains(" s]")){nativeS++;t.eq("native explicit s control",1,sheet.rules.size());List<String> sensitive=new ArrayList<String>();for(Node n:elements)if(!sheet.rules.isEmpty() && CssCascadeResolver.matches(sheet.rules.get(0),n))sensitive.add(n.name);t.eq("native s-sensitive matches",Collections.singletonList("anchor"),sensitive);}else {invalid++;t.eq("browser invalid gate "+selector,0,sheet.rules.size());}continue;}
            compared++;List<String> actual=new ArrayList<String>();
            for(Node n:elements)if(!sheet.rules.isEmpty() && CssCascadeResolver.matches(sheet.rules.get(0),n))actual.add(n.name);
            t.eq("Chromium Element.matches "+selector,v.get("matches"),actual);
        }
        t.eq("61 valid browser queries",61,compared);t.eq("4 invalid query gates",4,invalid);t.eq("1 native-only s control",1,nativeS);
        CssCascadeResolver resolver=new CssCascadeResolver(LpCssStylesheet.compileCss((String)input.get("stylesheet")));
        for(Object raw:(List<Object>)reference.get("computed")){
            Map<String,Object> v=(Map<String,Object>)raw;Node n=byName.get(v.get("node"));ComputedStyle cs=style(resolver,n);
            for(Map.Entry<String,String> e:((Map<String,String>)v.get("properties")).entrySet())t.eq("oracle specificity/inheritance "+n.name+e.getKey(),e.getValue(),cs.custom.get(e.getKey())==null?"":cs.custom.get(e.getKey()));
            if(n.name.equals("enabled") || n.name.equals("disabled")){
                Node pseudo=new Node();pseudo.origin=n;pseudo.parent=n;pseudo.tag=n.tag;pseudo.classes.addAll(n.classes);pseudo.state=StyledNode.BEFORE;
                ComputedStyle before=resolver.compute(pseudo,cs,new ViewportContext(1280,800,1,false));t.color("origin before color "+n.name,n.name.equals("enabled")?0xff00aa00:0xffaa0000,before.color);
            }
        }
    }
    static void adapter(TestSupport t)throws Exception {
        // Real production Element + ViewMirror.Node objects. No mirror/native-wire admission is claimed.
        dev.lakeport.runtime.ui.StyledDocument doc=new dev.lakeport.runtime.ui.StyledDocument(new ViewMirror(),new CssCascadeResolver(LpCssStylesheet.empty()));
        java.lang.reflect.Constructor<dev.lakeport.runtime.ui.StyledDocument.Element> ctor=dev.lakeport.runtime.ui.StyledDocument.Element.class.getDeclaredConstructor(dev.lakeport.runtime.ui.StyledDocument.class,long.class,int.class);ctor.setAccessible(true);
        dev.lakeport.runtime.ui.StyledDocument.Element element=ctor.newInstance(doc,1L,0);ViewMirror.Node model=new ViewMirror.Node(1,"input");model.enabled=true;
        java.lang.reflect.Field nf=element.getClass().getDeclaredField("node");nf.setAccessible(true);nf.set(element,model);
        List<String[]> attrs=Arrays.asList(new String[]{"data-x","double"},new String[]{"LABEL","AbC"},new String[]{"aria-expanded","true"},new String[]{"disabled","fake"},new String[]{"É","upper"},new String[]{"é","lower"});
        model.element=PresentationFixture.props(TagKind.INPUT,"probe","",Collections.emptyList(),attrs);
        java.lang.reflect.Constructor<?> pc=Class.forName("dev.lakeport.runtime.ui.ElementPresentation").getDeclaredConstructor(Object[].class);pc.setAccessible(true);
        java.lang.reflect.Field rf=element.getClass().getDeclaredField("record");rf.setAccessible(true);rf.set(element,pc.newInstance((Object)model.element));
        t.eq("real adapter preserves double-data short name","double",element.dataAttr("data-x"));t.eq("real adapter no second strip",null,element.dataAttr("x"));t.eq("real adapter ASCII name fold","AbC",element.dataAttr("label"));t.eq("real adapter uppercase Unicode distinct","upper",element.dataAttr("É"));t.eq("real adapter lowercase Unicode distinct","lower",element.dataAttr("é"));
        t.check("real enabled control means known disabled absence",element.standardAttribute("disabled").available && element.standardAttribute("disabled").value==null);t.check("real ARIA stays unknown despite data",!element.standardAttribute("aria-expanded").available);
        CssCascadeResolver resolver=new CssCascadeResolver(LpCssStylesheet.compileCss("input[disabled]{--disabled:yes}input:not([disabled]){--enabled:yes}[DATA-LABEL=abc i]{--ascii:yes}[data-data-x=double]{--double:yes}[aria-expanded=true]{--aria:bad}"));
        ComputedStyle style=resolver.compute(element,null,new ViewportContext(640,640,1,false));t.eq("real adapter enabled selector","yes",style.custom.get("--enabled"));t.eq("real adapter case-insensitive attribute","yes",style.custom.get("--ascii"));t.eq("real adapter double prefix selector","yes",style.custom.get("--double"));t.eq("real adapter ARIA not aliased",null,style.custom.get("--aria"));
        model.enabled=false;style=resolver.compute(element,null,new ViewportContext(640,640,1,false));t.eq("real disabled control attribute","",element.standardAttribute("disabled").value);t.eq("real adapter changed disabled selector","yes",style.custom.get("--disabled"));t.eq("real adapter changed enabled clears",null,style.custom.get("--enabled"));
    }
    static boolean mentions(LpCssStylesheet.Compound c,String key){
        if(Arrays.asList(c.classes).contains(key))return true;
        for(LpCssStylesheet.PseudoFunc f:c.pseudoFuncs){if(f.branches!=null)for(LpCssStylesheet.Compound[] chain:f.branches)for(LpCssStylesheet.Compound q:chain)if(mentions(q,key))return true;if(f.relBranches!=null)for(LpCssStylesheet.RelativeSelector rel:f.relBranches)for(LpCssStylesheet.Compound q:rel.compounds)if(mentions(q,key))return true;}return false;
    }
    static long utilityMatches(CssCascadeResolver r,Node node,String key){long out=0;for(LpCssStylesheet.Rule rule:r.matchedRules(node,new ViewportContext(1280,800,1,false,1,true)))for(LpCssStylesheet.Compound c:rule.chain)if(mentions(c,key)){out++;break;}return out;}
    static void tailwind(TestSupport t,String path)throws Exception{
        CssCascadeResolver r=new CssCascadeResolver(LpCssStylesheet.parse(TestSupport.read(path)));
        String[] keys={"has-[>_.choice]:bg-teal-600","has-[+_.peer]:border-2","has-[~_.later]:bg-teal-50","group-has-[>_.choice]:opacity-50","peer-has-[>_.deep]:opacity-75","dark:bg-teal-600","data-[label=abc_i]:bg-teal-600","data-[words~=beta]:font-bold","aria-expanded:bg-teal-50","not-data-[state=busy]:bg-teal-50","in-[.scope]:text-teal-700","[&:where(.scope_*)]:bg-teal-50"};
        for(int i=0;i<keys.length;i++){
            Node doc=new Node();doc.tag=TagKind.DOCUMENT;doc.complete=true;Node scope=doc.child(new Node()),group=scope.child(new Node()),target=group.child(new Node()),peer=group.child(new Node()),later=group.child(new Node());scope.classes.add("scope");scope.data.put("theme","dark");group.classes.add("group");peer.classes.add("peer");later.classes.add("later");target.classes.add(keys[i]);
            for(Node node:new Node[]{scope,group,target,peer,later})node.complete=true;
            Node choice=target.child(new Node());choice.classes.add("choice");Node deep=peer.child(new Node());deep.classes.add("deep");
            if(i==3){choice=group.child(new Node());choice.classes.add("choice");}
            if(i==4){group.children.remove(target);group.children.add(target);}
            target.data.put("label","AbC");target.data.put("words","alpha beta");target.data.put("state","ready");target.standard.put("aria-expanded","true");
            t.check("real TW positive selector "+keys[i],utilityMatches(r,target,keys[i])>0);ComputedStyle cs=style(r,target);
            if(i==1)t.near("real TW relative border",2,cs.borderTop);else if(i==3)t.near("real TW group has opacity",.5,cs.opacity);else if(i==4)t.near("real TW peer has opacity",.75,cs.opacity);else if(i==7)t.eq("real TW token font",700,cs.fontWeight);else {
                int expected=i==10?0xff00786f:(i==0||i==5||i==6)?0xff009689:0xfff0fdfa,actual=i==10?cs.color:cs.backgroundColor;
                for(int shift:new int[]{0,8,16,24})t.near("real TW independent palette "+keys[i]+" channel"+shift,(expected>>>shift)&255,(actual>>>shift)&255,1);
            }
            switch(i){case 0:choice.classes.clear();break;case 1:peer.classes.clear();break;case 2:later.classes.clear();break;case 3:choice.classes.clear();break;case 4:deep.classes.clear();break;case 5:scope.data.put("theme","light");break;case 6:target.data.put("label","abd");break;case 7:target.data.put("words","alphabetabeta");break;case 8:target.complete=false;break;case 9:target.data.put("state","busy");break;default:scope.classes.clear();break;}
            t.eq("real TW negative selector "+keys[i],0L,utilityMatches(r,target,keys[i]));
        }
        boolean checked=false;for(LpCssStylesheet.Rule rule:r.stylesheet().rules)for(LpCssStylesheet.Compound c:rule.chain)checked|=mentions(c,"peer-checked:block");t.check("real TW checked remains gated",!checked);
    }
    public static void main(String[] args)throws Exception{TestSupport t=run(args[0]);if(args.length>2)oracle(t,args[0],args[2]);for(int i=3;i<args.length;i++)tailwind(t,args[i]);TestSupport.write(args[1],TestSupport.json(t.toMap()));System.out.println("Selector predicates "+t.checks+" checks "+t.failures.size()+" failures");if(!t.ok())System.exit(1);}
}
