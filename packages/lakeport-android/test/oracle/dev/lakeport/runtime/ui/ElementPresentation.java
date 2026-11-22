package dev.lakeport.runtime.ui;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import dev.lakeport.runtime.css.TagKind;

/** Read-only CSS/interaction projection of one committed complete props snapshot. */
public final class ElementPresentation {
    public final int tagKind;
    public final long dragPayloadId, dropZoneId;
    public final String placeholder;
    public final List<String> classes;
    public final List<String[]> vars, attrs;
    private final boolean multiline;
    ElementPresentation(Object[] props) {
        Object[] c=(Object[])props[0], p=(Object[])props[6];
        int kind=((Number)c[0]).intValue();
        multiline=kind==2 && ((Number)c[4]).intValue()==1;
        tagKind=kind==0?((Number)c[1]).intValue():kind==1?TagKind.BUTTON:kind==2?(multiline?TagKind.TEXTAREA:TagKind.INPUT):kind==6?new int[]{TagKind.SPAN,TagKind.H1,TagKind.H2,TagKind.H3,TagKind.P}[((Number)c[1]).intValue()]:TagKind.DIV;
        placeholder=kind==2?(String)c[3]:"";
        dragPayloadId=props[7]==null?-1:((Number)props[7]).longValue();
        dropZoneId=props[8]==null?-1:((Number)props[8]).longValue();
        List<String> cl=new ArrayList<>();for(String x:((String)p[0]).split("[ \\t\\n\\r\\f]+"))if(!x.isEmpty())cl.add(x);
        classes=Collections.unmodifiableList(cl);vars=pairs((Object[])p[1]);attrs=pairs((Object[])p[2]);
    }
    private static List<String[]> pairs(Object[] values){List<String[]> out=new ArrayList<>();for(Object value:values){Object[] p=(Object[])value;out.add(new String[]{(String)p[0],(String)p[1]});}return Collections.unmodifiableList(out);}
    public boolean draggable(){return dragPayloadId>=0;}
    public boolean dropTarget(){return dropZoneId>=0;}
    public boolean multiline(){return multiline;}
}
