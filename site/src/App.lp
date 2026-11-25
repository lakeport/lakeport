import LakeportStyle
import LakeportRouter
import LakeportEffects
import Routes
import State
import Components
import HomeView
import DocsView
import PagesView
import Example.Checkout
set_option synthInstance.maxSize 4096

namespace App
open Lakeport.Signals LakeportStyle LakeportRouter LakeportEffects
open Site Site.Components Site.HomeView Site.DocsView Site.PagesView

abbrev V := StyledView UiEvent Nat

private def routeBody (s : AppState) : V :=
  match s.router.activeRoute with
  | .home => homePage s
  | .whyLean => whyLeanPage
  | .ecosystem => ecosystemPage
  | .showcase => showcasePage
  | .docsIndex => docsIndexPage
  | .docsPage slug => docsArticlePage s slug

def view (s : AppState) : V :=
  let r := s.router.activeRoute
  let url := routePath r
  let isHome := r == .home
  <RouterShell url={url} canBack={s.router.canGoBack} title={some (routeTitle r)}>
    <div
      class="min-h-screen bg-mist font-sans text-deep transition-colors dark:bg-abyss dark:text-foam"
      data-theme={if s.dark then "dark" else "light"}
    >
      {if isHome then <span>{""}</span> else siteHeader s false}
      {routeBody s}
      {siteFooter s}
    </div>
  </RouterShell>

inductive Msg where
  | effect (r : EffectResp)
  | router (r : RouterMsg)

def decodeNamed (id : Nat) (bytes : Lakeport.DataCodec.Bytes) : Except InboundError Msg :=
  match decodeEffectNamed? id bytes with
  | some r => r.map Msg.effect
  | none =>
    match decodeRouterNamed? id bytes with
    | some r => r.map Msg.router
    | none => .error (.codec .badTag)

def message (s : AppState) : Msg → AppState × List Term
  | .router (.navigate url) => (navigateToUrl s url, [])
  | .router .back => (bump { s with router := s.router.applyBack }, [])
  | .effect resp => handleEffect s resp

private def verifiedSample : Example.Checkout.Order :=
  Example.Checkout.step { subtotal := 0, discount := 0, charges := 0 } .charge

def app : StyledApp AppState Msg UiEvent Nat Term where
  initial := fun _ => {}
  view := view
  handleEvent := fun s ev event =>
    match event with
    | ⟨.click, _⟩ => some (handlePress s ev)
    | _ => none
  edit := fun s f v => some (handleEdit s f v, [])
  message := message
  decodeNamed := decodeNamed
  commandImage := fun _ => effectCommandImage
  appCommit := fun s => s.commit + verifiedSample.discount
  descriptor := "lakeport-site/3"
  profile := ⟨⟨32, 65536⟩, ⟨32, 65536⟩⟩

end App
