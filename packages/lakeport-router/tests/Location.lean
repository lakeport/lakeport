import LakeportRouter.RouterLaws
open LakeportRouter

def codec : UrlCodec Nat where
  toSegments n := [encodeNatSeg n]
  ofSegments
    | [s] => decodeNatSeg s
    | _ => none
instance : LawfulUrlCodec codec := ⟨decodeNatSeg_encodeNatSeg⟩

example : codec.parseUrl "/7" = some ⟨7, none, none⟩ := by decide +kernel
example : codec.parseUrl "/7?" = some ⟨7, some "", none⟩ := by decide +kernel
example : codec.parseUrl "/7#" = some ⟨7, none, some ""⟩ := by decide +kernel
example : codec.parseUrl "/7?#" = some ⟨7, some "", some ""⟩ := by decide +kernel
example : codec.parseUrl "#/7?a=1&a=2&&q=%23%3f%2F#part?x#y" =
    some ⟨7, some "a=1&a=2&&q=%23%3f%2F", some "part?x#y"⟩ := by decide +kernel
example : codec.formatUrl ⟨7, some "a=1&a=2&&q=%23%3f%2F", some "part?x#y"⟩ =
    "/7?a=1&a=2&&q=%23%3f%2F#part?x#y" := by decide +kernel
example : codec.parseUrl "/7#part?x" = some ⟨7, none, some "part?x"⟩ := by decide +kernel
example : codec.parseUrl "/bad?a=1" = none := by decide +kernel

def initial := (RouterState.ofRoot 1).navigateUrl codec (fun _ => .tab) 0 "/1?root#"
def pushed := initial.navigateUrl codec (fun _ => .push) 0 "#/2?x=1&x=2#p"
def sheet := pushed.navigateUrl codec (fun _ => .sheet) 0 "/3?#s"
example : pushed.currentUrl codec = "/2?x=1&x=2#p" := by decide +kernel
example : pushed.applyBack.currentUrl codec = "/1?root#" := by decide +kernel
example : sheet.applyBack.currentUrl codec = "/2?x=1&x=2#p" := by decide +kernel
example : (sheet.applyBack.setDrawer true).applyBack.currentUrl codec = "/2?x=1&x=2#p" := by decide +kernel
#print axioms UrlCodec.parseUrl_formatUrl
#print axioms UrlCodec.parseUrl_suffixes
#print axioms decodeNatSeg_encodeNatSeg
#print axioms RouterState.stepBack_decreases

-- Direct construction cannot misalign routes and suffixes.
example : (RouterState.mk ⟨1, some "root", none⟩ [⟨2, some "", some "f"⟩]
    (some ⟨3, none, some ""⟩) true).applyBack.activeLocation = ⟨2, some "", some "f"⟩ := rfl
example : (pushed.push 4).activeLocation = ⟨4, none, none⟩ := rfl
example : (pushed.switchTab 4).activeLocation = ⟨4, none, none⟩ := rfl
example : (pushed.openSheet 4).activeLocation = ⟨4, none, none⟩ := rfl
#print axioms RouterState.activeLocation_navigateLocation
