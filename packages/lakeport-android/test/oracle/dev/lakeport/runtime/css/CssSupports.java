package dev.lakeport.runtime.css;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Set;
import java.util.TreeSet;

/** Bounded CSS supports postfix program; UNKNOWN is never enabled by negation. */
public final class CssSupports {
    private CssSupports() {}
    public enum Truth { TRUE, FALSE, UNKNOWN;
        public Truth not() { return this == TRUE ? FALSE : this == FALSE ? TRUE : UNKNOWN; }
        public Truth and(Truth b) { return this == FALSE || b == FALSE ? FALSE : this == TRUE && b == TRUE ? TRUE : UNKNOWN; }
        public Truth or(Truth b) { return this == TRUE || b == TRUE ? TRUE : this == FALSE && b == FALSE ? FALSE : UNKNOWN; }
    }
    public static final class Instruction {
        public final int opcode;
        public final String property, value;
        public Instruction(int opcode, String property, String value) {
            this.opcode = opcode; this.property = property; this.value = value;
        }
        public String description() { return opcode == 1 ? "(" + property + ": " + value + ")" : property; }
    }
    public static final class Program {
        public static final Program EMPTY = new Program(Collections.<Instruction>emptyList());
        public final List<Instruction> instructions;
        public Program(List<Instruction> code) {
            if (code.size() > 256) throw new IllegalArgumentException("supports instruction limit");
            int depth = 0;
            for (Instruction i : code) {
                if (i.opcode == 1 || i.opcode == 5 || i.opcode == 6) {
                    if (i.property == null || i.property.isEmpty() || (i.opcode == 1 && i.value == null)) throw new IllegalArgumentException("supports missing payload");
                    if (++depth > 64) throw new IllegalArgumentException("supports stack limit");
                } else if (i.opcode == 2) {
                    if (depth < 1) throw new IllegalArgumentException("supports NOT underflow");
                } else if (i.opcode == 3 || i.opcode == 4) {
                    if (depth < 2) throw new IllegalArgumentException("supports binary underflow");
                    depth--;
                } else throw new IllegalArgumentException("unknown supports opcode");
            }
            if (!code.isEmpty() && depth != 1) throw new IllegalArgumentException("supports final stack");
            instructions = Collections.unmodifiableList(new ArrayList<Instruction>(code));
        }
        public Truth evaluate() {
            if (instructions.isEmpty()) return Truth.TRUE;
            Truth[] stack = new Truth[64]; int n = 0;
            for (Instruction i : instructions) {
                switch (i.opcode) {
                    case 1: stack[n++] = declaration(i.property, i.value); break;
                    case 5: stack[n++] = Truth.UNKNOWN; break;
                    case 6: stack[n++] = Truth.FALSE; break;
                    case 2: stack[n-1] = stack[n-1].not(); break;
                    case 3: n--; stack[n-1] = stack[n-1].and(stack[n]); break;
                    case 4: n--; stack[n-1] = stack[n-1].or(stack[n]); break;
                    default: throw new AssertionError();
                }
            }
            return stack[0];
        }
        public Set<String> unknownQueries() {
            Set<String> out = new TreeSet<String>();
            for (Instruction i : instructions) if (i.opcode == 5 || (i.opcode == 1 && declaration(i.property, i.value) == Truth.UNKNOWN)) out.add(i.description());
            return Collections.unmodifiableSet(out);
        }
        public Program and(Program other) {
            if (instructions.isEmpty()) return other;
            if (other.instructions.isEmpty()) return this;
            List<Instruction> out = new ArrayList<Instruction>(instructions); out.addAll(other.instructions); out.add(new Instruction(3, null, null));
            return new Program(out);
        }
    }
    private static boolean oneOf(String s, String list) { for (String word : list.split(" ")) if (word.equals(s)) return true; return false; }
    /** Explicit capability catalogue, not registry-name acceptance. Remaining values stay UNKNOWN. */
    public static Truth declaration(String property, String raw) {
        String normalized=stripPriority(raw);
        if (normalized == null || !validValue(normalized)) return Truth.FALSE;
        String p = CssParse.lower(property.trim()), v = CssParse.lower(normalized.trim());
        if (p.startsWith("--") && p.length() > 2) return Truth.TRUE;
        if (v.isEmpty()) return Truth.FALSE;
        String physical = CssProperties.physical(p);
        if (CssProperties.isIgnored(p) || (physical == null && !CssProperties.isShorthand(p))) return Truth.FALSE;
        if (physical != null) p = physical;
        if (v.contains("var(")) return Truth.UNKNOWN;
        if (p.equals("color") || p.equals("background-color") || p.equals("outline-color") || p.startsWith("border-") && p.endsWith("-color")) {
            if (oneOf(v,"inherit initial unset revert revert-layer")) return Truth.TRUE;
            if (oneOf(v,"canvas canvastext linktext visitedtext activetext buttonface buttontext buttonborder field fieldtext highlight highlighttext selecteditem selecteditemtext mark marktext graytext accentcolor accentcolortext")) return Truth.UNKNOWN;
            long color = CssColor.parse(v, 0xff000000);
            if (color != CssColor.INVALID) return Truth.TRUE;
            String fn=CssParse.functionName(v);
            if (v.indexOf('\\') >= 0 || fn != null && (!oneOf(fn,"rgb rgba hsl hsla hwb lab lch oklab oklch color color-mix") || v.contains("from ") || v.matches(".*\\bnone\\b.*") || fn.equals("color") || fn.equals("color-mix"))) return Truth.UNKNOWN;
            return Truth.FALSE;
        }
        if (p.equals("appearance")) return oneOf(v,"auto none inherit initial unset revert revert-layer") ? Truth.UNKNOWN : Truth.FALSE;
        String keywords = null;
        switch (p) {
            case "display": keywords = "none contents block inline inline-block flex inline-flex grid inline-grid"; break;
            case "position": keywords = "static relative absolute fixed sticky"; break;
            case "box-sizing": keywords = "border-box content-box"; break;
            case "visibility": keywords = "visible hidden"; break;
            case "overflow-x": case "overflow-y": keywords = "visible hidden clip scroll auto"; break;
            case "text-align": keywords = "left right center start end"; break;
            case "text-transform": keywords = "none uppercase lowercase capitalize"; break;
            case "font-style": keywords = "normal italic"; break;
            case "flex-direction": keywords = "row row-reverse column column-reverse"; break;
            case "white-space": keywords = "normal nowrap pre pre-wrap pre-line"; break;
            case "flex-wrap": keywords = "nowrap wrap wrap-reverse"; break;
            default: break;
        }
        if (p.equals("display") && oneOf(v,"table inline-table table-row table-cell table-row-group table-header-group table-footer-group table-column table-column-group table-caption list-item flow-root ruby ruby-base ruby-text ruby-base-container ruby-text-container run-in block-flow flow -webkit-box -webkit-inline-box")) return Truth.UNKNOWN;
        if (p.equals("visibility") && v.equals("collapse") || p.equals("font-style") && v.startsWith("oblique") || p.equals("text-align") && v.equals("justify")) return Truth.UNKNOWN;
        if (keywords != null) return oneOf(v, keywords + " inherit initial unset revert revert-layer") ? Truth.TRUE : Truth.FALSE;
        if (p.equals("pointer-events")) return oneOf(v,"auto none inherit initial unset revert revert-layer") ? Truth.TRUE : Truth.FALSE;
        if (p.equals("line-height")) {
            if (oneOf(v,"normal inherit initial unset revert revert-layer")) return Truth.TRUE;
            double n=CssMathEvaluator.evaluateNumber(v);
            if (Double.isFinite(n)) return n>=0 ? Truth.TRUE : Truth.FALSE;
            CssMathEvaluator.Expr expr=CssMathEvaluator.parse(v);
            return expr!=null && expr.isLengthCompatible() && !v.startsWith("-") ? Truth.TRUE : Truth.FALSE;
        }
        if (p.equals("font-weight")) {
            if (oneOf(v,"normal bold inherit initial unset revert revert-layer")) return Truth.TRUE;
            double n=CssParse.number(v); return Double.isFinite(n) && n>=1 && n<=1000 ? Truth.TRUE : Truth.FALSE;
        }
        if (p.equals("opacity") || p.equals("flex-grow") || p.equals("flex-shrink")) {
            if (oneOf(v,"inherit initial unset revert revert-layer")) return Truth.TRUE;
            double n = p.equals("opacity") && v.endsWith("%") ? CssParse.number(v.substring(0,v.length()-1))/100 : CssMathEvaluator.evaluateNumber(v);
            return Double.isFinite(n) && (p.equals("opacity") || n >= 0) ? Truth.TRUE : Truth.FALSE;
        }
        if (oneOf(p, "width height min-width min-height max-width max-height margin-top margin-right margin-bottom margin-left padding-top padding-right padding-bottom padding-left top right bottom left font-size row-gap column-gap flex-basis letter-spacing word-spacing")) {
            if (oneOf(v, "inherit initial unset revert revert-layer")) return Truth.TRUE;
            if (v.equals("auto") && oneOf(p,"width height min-width min-height top right bottom left flex-basis margin-top margin-right margin-bottom margin-left")) return Truth.TRUE;
            if (v.equals("none") && (p.equals("max-width") || p.equals("max-height"))) return Truth.TRUE;
            if (v.equals("normal") && oneOf(p,"letter-spacing word-spacing")) return Truth.TRUE;
            if (v.matches("[+-]?(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)(?:cqw|cqh|cqi|cqb|cqmin|cqmax|dvh|dvw|svh|svw|lvh|lvw)")) return Truth.UNKNOWN;
            CssMathEvaluator.Expr expr = CssMathEvaluator.parse(v);
            boolean negativeAllowed = p.startsWith("margin-") || oneOf(p,"top right bottom left letter-spacing word-spacing");
            if (!negativeAllowed && v.startsWith("-")) return Truth.FALSE;
            return expr != null && expr.isLengthCompatible() ? Truth.TRUE : Truth.FALSE;
        }
        return Truth.UNKNOWN;
    }
    private static String stripPriority(String s) {
        int depth=0,quote=0;boolean escape=false;
        for(int i=0;i<s.length();i++) {
            char c=s.charAt(i);if(escape){escape=false;continue;}if(c=='\\'){escape=true;continue;}
            if(quote!=0){if(c==quote)quote=0;continue;}if(c=='\''||c=='"'){quote=c;continue;}
            if(c=='('||c=='['||c=='{')depth++;if(c==')'||c==']'||c=='}')depth--;
            if(c=='!' && depth==0)return s.substring(i+1).trim().equalsIgnoreCase("important") ? s.substring(0,i) : null;
        }
        return s;
    }
    private static boolean startsNot(String s) { return s.length()>3 && CssParse.lower(s).startsWith("not") && Character.isWhitespace(s.charAt(3)); }
    private static boolean validValue(String s) {
        char[] stack=new char[s.length()];int n=0,quote=0;boolean escape=false;
        for(int i=0;i<s.length();i++) {
            char c=s.charAt(i);
            if(escape){escape=false;continue;}if(c=='\\'){escape=true;continue;}
            if(quote!=0){if(c==quote)quote=0;else if(c=='\n'||c=='\r'||c=='\f')return false;continue;}
            if(c=='\''||c=='"'){quote=c;continue;}
            if(c=='('||c=='['||c=='{')stack[n++]=c;
            if(c==')'||c==']'||c=='}'){if(n==0)return false;char open=stack[--n];if((c==')'&&open!='(')||(c==']'&&open!='[')||(c=='}'&&open!='{'))return false;}
            if(n==0 && c==';')return false;
            if(n==0 && c=='!' && s.substring(i+1).trim().equalsIgnoreCase("important"))return false;
        }
        return n==0 && quote==0 && !escape;
    }
    public static Program parse(String raw) {
        if (raw == null || raw.length() > 65536) return null;
        try { List<Instruction> code = parseCondition(raw.trim(), 0); return code == null ? null : new Program(code); }
        catch (IllegalArgumentException ex) { return null; }
    }
    private static List<Instruction> parseCondition(String s, int nesting) {
        if (nesting > 64 || s.isEmpty()) return null;
        List<String> parts = new ArrayList<String>(); List<Integer> ops = new ArrayList<Integer>();
        int depth=0, quote=0, start=0; boolean escape=false;
        for (int i=0; i<s.length(); i++) {
            char c=s.charAt(i);
            if (escape) { escape=false; continue; }
            if (c=='\\') { escape=true; continue; }
            if (quote!=0) { if(c==quote) quote=0; continue; }
            if(c=='\'' || c=='"') { quote=c; continue; }
            if(c=='(') depth++; else if(c==')') { if(--depth<0)return null; }
            if(depth==0 && (Character.isWhitespace(c) || c==')')) {
                int k=c==')' ? i+1 : i; while(k<s.length() && Character.isWhitespace(s.charAt(k)))k++;
                int end=k; while(end<s.length() && Character.isLetter(s.charAt(end)))end++;
                String word=CssParse.lower(s.substring(k,end));
                if((word.equals("and") || word.equals("or")) && end<s.length() && Character.isWhitespace(s.charAt(end))) {
                    parts.add(s.substring(start,c==')' ? i+1 : i).trim());ops.add(word.equals("and")?3:4);start=end;i=end-1;
                }
            }
        }
        if(depth!=0 || quote!=0 || escape)return null;
        if(!ops.isEmpty()) {
            List<Instruction> out=new ArrayList<Instruction>();parts.add(s.substring(start).trim());
            for(int i=0;i<parts.size();i++) {
                if(i>0 && !ops.get(i-1).equals(ops.get(0)))return null;
                // NOT cannot participate in an ungrouped chain in supports grammar.
                if(startsNot(parts.get(i)))return null;
                List<Instruction> child=parseCondition(parts.get(i),nesting+1);if(child==null)return null;
                out.addAll(child);if(i>0)out.add(new Instruction(ops.get(0),null,null));
            }
            return out;
        }
        String lower=CssParse.lower(s);
        if(lower.startsWith("not") && s.length()>3 && Character.isWhitespace(s.charAt(3))) {
            String rest=s.substring(3).trim();if(!rest.startsWith("(") && !rest.matches("[a-zA-Z-]+\\(.*"))return null;
            List<Instruction> child=parseCondition(rest,nesting+1);if(child==null)return null;
            child.add(new Instruction(2,null,null));return child;
        }
        List<Instruction> out=new ArrayList<Instruction>();
        if(s.charAt(0)=='(' && s.charAt(s.length()-1)==')') {
            // Ensure these parentheses enclose the complete expression.
            int d=0;quote=0;escape=false;int colon=-1;
            for(int i=0;i<s.length();i++) {
                char c=s.charAt(i);if(escape){escape=false;continue;}if(c=='\\'){escape=true;continue;}
                if(quote!=0){if(c==quote)quote=0;continue;}if(c=='\''||c=='"'){quote=c;continue;}
                if(c=='(')d++;if(c==')'){d--;if(d==0 && i!=s.length()-1)return null;}if(c==':' && d==1 && colon<0)colon=i;
            }
            if(colon>=0) {
                String prop=s.substring(1,colon).trim(),value=s.substring(colon+1,s.length()-1).trim();
                if(!prop.matches("(?:--[a-zA-Z0-9_-]+|-?[a-zA-Z][a-zA-Z0-9_-]*)"))return null;
                
                out.add(new Instruction(1,prop,value));return out;
            }
            String inner=s.substring(1,s.length()-1).trim();
            if(inner.startsWith("(") || startsNot(inner) || inner.matches("[a-zA-Z_-][a-zA-Z0-9_-]*\\(.*"))return parseCondition(inner,nesting+1);
            if(inner.isEmpty())return null;
            out.add(new Instruction(6,s,null));return out;
        }
        int open=s.indexOf('(');
        if(open>0 && s.endsWith(")") && s.substring(0,open).matches("[a-zA-Z_-][a-zA-Z0-9_-]*")) {
            int d=0,q=0;boolean escaped=false;
            for(int k=open;k<s.length();k++) {
                char c=s.charAt(k);if(escaped){escaped=false;continue;}if(c=='\\'){escaped=true;continue;}
                if(q!=0){if(c==q)q=0;continue;}if(c=='\''||c=='"'){q=c;continue;}
                if(c=='(')d++;if(c==')' && --d==0 && k!=s.length()-1)return null;
            }
            String fn=CssParse.lower(s.substring(0,open));
            out.add(new Instruction(oneOf(fn,"selector font-tech font-format")?5:6,s,null));return out;
        }
        return null;
    }

}
