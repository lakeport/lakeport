import Init
import Lakeport.View.Controls

/- Bounded compatibility probe, not a frozen frontend grammar. -/
declare_syntax_cat lakeportAttr
syntax ident "=" "{" term "}" : lakeportAttr
declare_syntax_cat lakeportChild
syntax str : lakeportChild
syntax "{" term "}" : lakeportChild
syntax "<" ident lakeportAttr* "/>" : lakeportChild
syntax "<" "Group" ">" lakeportChild* "</" "Group" ">" : lakeportChild
syntax "lakeportChild%" lakeportChild : term
syntax "<" ident lakeportAttr* "/>" : term
syntax "<" "Group" ">" lakeportChild* "</" "Group" ">" : term
macro_rules
  | `(lakeportChild% $s:str) => `(ViewApi.View.text $s)
  | `(lakeportChild% {$v:term}) => `($v)
  | `(lakeportChild% < $tag:ident $[$name:ident = {$value:term}]* />) =>
      `($tag { $[$name:ident := $value],* })
  | `(lakeportChild% < Group > $[$children:lakeportChild]* </ Group >) =>
      `(Lakeport.View.Controls.Group [$[lakeportChild% $children],*])
  | `(< $tag:ident $[$name:ident = {$value:term}]* />) =>
      `($tag { $[$name:ident := $value],* })
  | `(< Group > $[$children:lakeportChild]* </ Group >) =>
      `(Lakeport.View.Controls.Group [$[lakeportChild% $children],*])
