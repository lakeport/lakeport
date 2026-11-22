import LakeportStyle
import LakeportMdx
import Routes
import State
import docs.CatalogGen
import docs.Registry
set_option synthInstance.maxSize 4096

namespace Site.Components
open LakeportStyle LakeportMdx Site Site.Docs

abbrev V := StyledView UiEvent Nat

def claudePrompt : String :=
  "Scaffold this app with npx create-lakeport (github.com/lakeport/lakeport), using standard CSS (or add @lakeport/plugin-tailwind if using Tailwind) and lakeport mcp. Put the state model and the rules it must obey in a verified Lean 4 module so lakeport check fails on any invalid transition."

def isDocsRoute (r : SiteRoute) : Bool :=
  match r with
  | .docsIndex | .docsPage _ => true
  | _ => false

private def tokSpanDark (txt : String) : TokKind → V
  | .plain => <span class="syn-dark-plain">{txt}</span>
  | .keyword => <span class="syn-dark-keyword">{txt}</span>
  | .tactic => <span class="syn-dark-tactic">{txt}</span>
  | .typeName => <span class="syn-dark-type">{txt}</span>
  | .decl => <span class="syn-dark-decl">{txt}</span>
  | .stringLit => <span class="syn-dark-string">{txt}</span>
  | .comment => <span class="syn-dark-comment">{txt}</span>
  | .tag => <span class="syn-dark-tag">{txt}</span>
  | .attr => <span class="syn-dark-attr">{txt}</span>
  | .number => <span class="syn-dark-number">{txt}</span>

private def tokSpanLight (txt : String) : TokKind → V
  | .plain => <span class="syn-light-plain">{txt}</span>
  | .keyword => <span class="syn-light-keyword">{txt}</span>
  | .tactic => <span class="syn-light-tactic">{txt}</span>
  | .typeName => <span class="syn-light-type">{txt}</span>
  | .decl => <span class="syn-light-decl">{txt}</span>
  | .stringLit => <span class="syn-light-string">{txt}</span>
  | .comment => <span class="syn-light-comment">{txt}</span>
  | .tag => <span class="syn-light-tag">{txt}</span>
  | .attr => <span class="syn-light-attr">{txt}</span>
  | .number => <span class="syn-light-number">{txt}</span>

private def renderCodeLine (darkSurface : Bool) (toks : List (TokKind × String)) : V :=
  if toks.isEmpty then
    <div class="min-h-5 whitespace-pre">{" "}</div>
  else
    <div class="min-h-5 whitespace-pre">
      {toks.zipIdx.map fun ((kind, txt), j) =>
        <span key={j}>{if darkSurface then tokSpanDark txt kind else tokSpanLight txt kind}</span>}
    </div>

def highlightedCode (lang code : String) (darkSurface : Bool) : V :=
  let lines := highlightCode lang code
  <div class="overflow-x-auto px-5 py-4 font-mono text-xs leading-relaxed sm:text-[13px]">
    {lines.zipIdx.map fun (toks, i) =>
      <div key={i}>{renderCodeLine darkSurface toks}</div>}
  </div>

def mdxHooks (s : AppState) : RenderHooks UiEvent Nat where
  onNavigate := UiEvent.nav
  onCopy := UiEvent.copy
  copiedKey := s.copiedKey.getD ""
  anchorHref := fun slug => "https://lakeport.dev" ++ routePath s.router.activeRoute ++ "#" ++ slug
  renderWidget := fun _ _ => <span>{""}</span>

private def navBtn (active onWater : Bool) (label href : String) : V :=
  if onWater then
    if active then
      <button class="cursor-pointer border-b-2 border-shallows py-1 text-sm font-medium text-foam" onClick={UiEvent.nav href}>{label}</button>
    else
      <button class="cursor-pointer border-b-2 border-transparent py-1 text-sm text-foam/80 transition hover:text-foam" onClick={UiEvent.nav href}>{label}</button>
  else
    if active then
      <button class="cursor-pointer border-b-2 border-lake py-1 text-sm font-medium text-deep dark:border-shallows dark:text-foam" onClick={UiEvent.nav href}>{label}</button>
    else
      <button class="cursor-pointer border-b-2 border-transparent py-1 text-sm text-stone-700 transition hover:text-deep dark:text-foam/75 dark:hover:text-foam" onClick={UiEvent.nav href}>{label}</button>

private def mobileNavBtn (active : Bool) (label href : String) : V :=
  if active then
    <button class="w-full cursor-pointer border-l-2 border-lake py-2.5 pl-4 text-left text-sm font-medium text-deep dark:border-shallows dark:text-foam" onClick={UiEvent.nav href}>{label}</button>
  else
    <button class="w-full cursor-pointer border-l-2 border-transparent py-2.5 pl-4 text-left text-sm text-stone-700 hover:text-deep dark:text-foam/80 dark:hover:text-foam" onClick={UiEvent.nav href}>{label}</button>

private def extLink (href label cls : String) (fallback : V) : V :=
  <native-view
    class="inline-flex items-center"
    view="dev.lakeport.site.extlink"
    props={[("href", .string href), ("label", .string label), ("cls", .string cls)]}
  >
    {fallback}
  </native-view>

private def headerInner (s : AppState) (onWater : Bool) : V :=
  let r := s.router.activeRoute
  let logoSrc :=
    if onWater || s.dark then
      "/assets/logo/lakeport-logo-reverse.svg"
    else
      "/assets/logo/lakeport-logo.svg"
  let themeLabel := if s.dark then "Light" else "Dark"
  let menuLabel := if s.mobileNavOpen then "Close" else "Menu"
  <div class="flex w-full items-center justify-between gap-6">
    <button class="inline-flex cursor-pointer items-center" label="Lakeport home" onClick={UiEvent.nav "/"}>
      <img src={logoSrc} alt="Lakeport" class="h-7 w-auto sm:h-8" />
    </button>

    <div class="flex items-center gap-6">
      <nav class="hidden items-center gap-6 md:flex">
        {navBtn (isDocsRoute r) onWater "Docs" "/docs/introduction"}
        {navBtn (r == .whyLean) onWater "Why Lean" "/why-lean"}
        {navBtn (r == .ecosystem) onWater "Packages" "/ecosystem"}
        {navBtn (r == .showcase) onWater "Examples" "/showcase"}
        {if onWater then
          extLink "https://github.com/lakeport/lakeport" "GitHub"
            "border-b-2 border-transparent py-1 text-sm text-foam/80 transition hover:text-foam"
            <span class="border-b-2 border-transparent py-1 text-sm text-foam/80 transition hover:text-foam">GitHub</span>
         else
          extLink "https://github.com/lakeport/lakeport" "GitHub"
            "border-b-2 border-transparent py-1 text-sm text-stone-700 transition hover:text-deep dark:text-foam/75 dark:hover:text-foam"
            <span class="border-b-2 border-transparent py-1 text-sm text-stone-700 transition hover:text-deep dark:text-foam/75 dark:hover:text-foam">GitHub</span>}
      </nav>

      {if onWater then
        <button class="cursor-pointer border-l border-foam/20 pl-5 text-sm text-foam/80 transition hover:text-foam" onClick={UiEvent.toggleTheme}>
          {themeLabel}
        </button>
       else
        <button class="cursor-pointer border-l border-stone-200 pl-5 text-sm text-stone-700 transition hover:text-deep dark:border-stone-800 dark:text-foam/80 dark:hover:text-foam" onClick={UiEvent.toggleTheme}>
          {themeLabel}
        </button>}

      {if onWater then
        <button class="cursor-pointer rounded border border-foam/25 px-3 py-1.5 font-mono text-xs text-foam md:hidden" label="Toggle navigation" onClick={UiEvent.toggleMobileNav}>
          {menuLabel}
        </button>
       else
        <button class="cursor-pointer rounded border border-stone-300 px-3 py-1.5 font-mono text-xs text-deep md:hidden dark:border-stone-700 dark:text-foam" label="Toggle navigation" onClick={UiEvent.toggleMobileNav}>
          {menuLabel}
        </button>}
    </div>
  </div>

private def mobileDrawer (s : AppState) : V :=
  let r := s.router.activeRoute
  if s.mobileNavOpen then
    <div class="border-t border-stone-200 bg-mist px-6 py-4 md:hidden dark:border-stone-800 dark:bg-abyss">
      <div class="flex flex-col gap-1">
        {mobileNavBtn (r == .home) "Overview" "/"}
        {mobileNavBtn (isDocsRoute r) "Docs" "/docs/introduction"}
        {mobileNavBtn (r == .docsIndex) "All 15 chapters" "/docs"}
        {mobileNavBtn (r == .whyLean) "Why Lean" "/why-lean"}
        {mobileNavBtn (r == .ecosystem) "Packages" "/ecosystem"}
        {mobileNavBtn (r == .showcase) "Examples" "/showcase"}
        {extLink "https://github.com/lakeport/lakeport" "GitHub"
          "w-full border-l-2 border-transparent py-2.5 pl-4 text-left text-sm text-stone-700 hover:text-deep dark:text-foam/80 dark:hover:text-foam"
          <span class="w-full border-l-2 border-transparent py-2.5 pl-4 text-left text-sm text-stone-700 hover:text-deep dark:text-foam/80 dark:hover:text-foam">GitHub</span>}
      </div>
    </div>
  else
    <span>{""}</span>

def siteHeader (s : AppState) (onWater : Bool) : V :=
  let wide := isDocsRoute s.router.activeRoute
  if onWater then
    <header class="relative z-20 border-b border-foam/12">
      <div class="mx-auto flex max-w-6xl items-center justify-between px-6 py-4 sm:px-10">
        {headerInner s true}
      </div>
      {mobileDrawer s}
    </header>
  else if wide then
    <header class="sticky top-0 z-30 border-b border-stone-200 bg-mist dark:border-stone-800 dark:bg-abyss">
      <div class="mx-auto flex max-w-7xl items-center justify-between px-6 py-4 sm:px-8">
        {headerInner s false}
      </div>
      {mobileDrawer s}
    </header>
  else
    <header class="sticky top-0 z-30 border-b border-stone-200 bg-mist dark:border-stone-800 dark:bg-abyss">
      <div class="mx-auto flex max-w-6xl items-center justify-between px-6 py-4 sm:px-10">
        {headerInner s false}
      </div>
      {mobileDrawer s}
    </header>

private def footerNavBtn (label href : String) : V :=
  <button
    class="block cursor-pointer py-1 text-left text-sm text-stone-700 transition hover:text-lake dark:text-foam/75 dark:hover:text-shallows"
    onClick={UiEvent.nav href}
  >{label}</button>

def siteFooter (s : AppState) : V :=
  <footer class="border-t border-stone-200 bg-mist dark:border-stone-800 dark:bg-abyss">
    <div class="mx-auto max-w-6xl px-6 py-14 sm:px-10">
      <div class="grid grid-cols-1 gap-10 md:grid-cols-12">
        <div class="md:col-span-4">
          <button class="inline-flex cursor-pointer items-center" label="Lakeport home" onClick={UiEvent.nav "/"}>
            <img
              src={if s.dark then "/assets/logo/lakeport-logo-reverse.svg" else "/assets/logo/lakeport-logo.svg"}
              alt="Lakeport"
              class="h-7 w-auto"
            />
          </button>
          <p class="mt-4 max-w-xs text-sm leading-relaxed text-stone-600 dark:text-stone-300">
            Apps your agents can prove. An open-source Lean 4 framework for native and web applications.
          </p>
          <div class="mt-4">
            {extLink "https://github.com/lakeport/lakeport" "github.com/lakeport/lakeport"
              "font-mono text-xs text-lake underline decoration-lake/40 underline-offset-4 hover:decoration-lake dark:text-shallows dark:decoration-shallows/40 dark:hover:decoration-shallows"
              <span class="font-mono text-xs text-lake underline decoration-lake/40 underline-offset-4 hover:decoration-lake dark:text-shallows dark:decoration-shallows/40 dark:hover:decoration-shallows">github.com/lakeport/lakeport</span>}
          </div>
        </div>

        <div class="md:col-span-3">
          <div class="text-xs font-semibold text-deep dark:text-foam">
            Manual
          </div>
          <div class="mt-3 space-y-1">
            {footerNavBtn "Introduction" "/docs/introduction"}
            {footerNavBtn "Installation" "/docs/installation"}
            {footerNavBtn "Your first verified app" "/docs/getting-started"}
            {footerNavBtn "Client state & proofs" "/docs/pure-core-and-proofs"}
            {footerNavBtn "Versioned contracts" "/docs/versioned-contracts"}
            {footerNavBtn "All 15 chapters" "/docs"}
          </div>
        </div>

        <div class="md:col-span-3">
          <div class="text-xs font-semibold text-deep dark:text-foam">
            Platform & SDKs
          </div>
          <div class="mt-3 space-y-1">
            {footerNavBtn "Views & .lp syntax" "/docs/views-and-tsx"}
            {footerNavBtn "Styling & CSS engine" "/docs/styling-and-lpcss"}
            {footerNavBtn "Routing & static sites" "/docs/routing-and-ssg"}
            {footerNavBtn "Effects & device plugins" "/docs/effects-and-offline"}
            {footerNavBtn "CLI & MCP reference" "/docs/cli-and-mcp"}
            {footerNavBtn "Compiler & runtime internals" "/docs/compiler-and-runtime"}
          </div>
        </div>

        <div class="md:col-span-2">
          <div class="text-xs font-semibold text-deep dark:text-foam">
            Explore
          </div>
          <div class="mt-3 space-y-1">
            {footerNavBtn "Why Lean" "/why-lean"}
            {footerNavBtn "Packages" "/ecosystem"}
            {footerNavBtn "Examples" "/showcase"}
            {footerNavBtn "Architecture overview" "/docs/architecture-overview"}
            {footerNavBtn "Contributor guide" "/docs/contributor-guide"}
          </div>
        </div>
      </div>

      <div class="mt-12 flex flex-col items-start justify-between gap-3 border-t border-stone-200 pt-6 text-xs text-stone-600 sm:flex-row sm:items-center dark:border-stone-800 dark:text-stone-300">
        <span>Built with Lakeport: static HTML pre-rendered and hydrated into WebAssembly.</span>
        <span class="font-mono">Apache-2.0 · /llms.txt</span>
      </div>
    </div>
  </footer>

end Site.Components
