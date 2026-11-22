import LakeportRouter
import LakeportEffects
import LakeportStyle.Memo
import LakeportMdx.Ast
import LakeportMdx.Parser
import Routes
import docs.Registry
/-!
# `Site.State` : Pure Application State, Events & Verified MDX Cache
-/
namespace Site
open LakeportRouter LakeportEffects LakeportStyle LakeportMdx Lakeport.Signals Site.Docs

inductive UiEvent where
  | nav (href : String)
  | toggleTheme
  | toggleMobileNav
  | copy (key text : String)
  | clearDocsSearch
  deriving DecidableEq, Repr, Inhabited

structure AppState where
  router : RouterState SiteRoute := RouterState.ofRoot .home
  dark : Bool := false
  mobileNavOpen : Bool := false
  docsSearch : String := ""
  copiedKey : Option String := none
  clearTimerReqId : Nat := 0
  nextReqId : Nat := 1
  commit : Nat := 0
  docCache : MemoCell (Option DocSlug) MdxDoc (fun | some slug => parseDocSlug slug | none => {}) :=
    MemoCell.init (fun | some slug => parseDocSlug slug | none => {}) none

instance : Inhabited AppState := ⟨{}⟩

def syncCaches (s : AppState) : AppState :=
  let activeSlug := match s.router.activeRoute with
    | .docsPage slug => some slug
    | _ => s.docCache.input
  { s with docCache := s.docCache.refresh activeSlug }

def bump (s : AppState) : AppState :=
  syncCaches { s with commit := s.commit + 1 }

def navigateToUrl (s : AppState) (rawUrl : String) : AppState :=
  let target := parseSiteUrl rawUrl
  bump { s with
    router := s.router.navigateRoute classifyRoute target
    mobileNavOpen := false }

def triggerCopy (s : AppState) (key text : String) : AppState × List Term :=
  let clipId := s.nextReqId
  let timerId := s.nextReqId + 1
  let cmds : List Term :=
    [ (EffectReq.clipboardWrite clipId text).toTerm
    , (EffectReq.sleepMs timerId 2200).toTerm ]
  ( bump { s with
      copiedKey := some key
      clearTimerReqId := timerId
      nextReqId := s.nextReqId + 2 }
  , cmds )

def handlePress (s : AppState) : UiEvent → AppState × List Term
  | .nav href => (navigateToUrl s href, [])
  | .toggleTheme => (bump { s with dark := !s.dark }, [])
  | .toggleMobileNav => (bump { s with mobileNavOpen := !s.mobileNavOpen }, [])
  | .copy key text => triggerCopy s key text
  | .clearDocsSearch => (bump { s with docsSearch := "" }, [])

def handleEdit (s : AppState) (field : Nat) (val : String) : AppState :=
  match field with
  | 1 => bump { s with docsSearch := val }
  | _ => s

def handleEffect (s : AppState) (resp : EffectResp) : AppState × List Term :=
  match resp with
  | .timerFired reqId =>
    if reqId == s.clearTimerReqId then
      (bump { s with copiedKey := none }, [])
    else
      (s, [])
  | _ => (s, [])

end Site
