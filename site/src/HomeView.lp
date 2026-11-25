import LakeportStyle
import LakeportMdx
import Routes
import State
import Components
import docs.CatalogGen
import docs.Registry
set_option synthInstance.maxSize 4096

namespace Site.HomeView
open LakeportStyle LakeportMdx Site Site.Docs Site.Components

abbrev V := StyledView UiEvent Nat

private def aboveWaterlineSrc : String :=
  String.intercalate "\n"
    [ "def step (o : Order) : Action → Order"
    , "  | .applyDiscount amount =>"
    , "    if o.charges = 0 then"
    , "      { o with discount := min o.subtotal amount }"
    , "    else o"
    , "  | .charge =>"
    , "    if o.charges = 0 then { o with charges := 1 } else o"
    , ""
    , "def view (o : Order) : StyledView Action Nat :="
    , "  <div class=\"checkout-row\">"
    , "    <span>Total: ${o.subtotal - o.discount}</span>"
    , "    <button onClick={.charge}>Pay</button>"
    , "  </div>"
    ]

private def belowWaterlineSrc : String :=
  String.intercalate "\n"
    [ "def Order.valid (o : Order) : Prop :="
    , "  o.discount ≤ o.subtotal ∧ o.charges ≤ 1"
    , ""
    , "theorem step_preserves_valid (o : Order)"
    , "    (a : Action) (h : o.valid) :"
    , "    (step o a).valid := by"
    , "  cases a with"
    , "  | applyDiscount amount =>"
    , "    unfold step Order.valid at *"
    , "    by_cases hc : o.charges = 0 <|>"
    , "      simp [hc, Nat.min_le_left, h.1, h.2]"
    , "  | charge =>"
    , "    unfold step Order.valid at *"
    , "    by_cases hc : o.charges = 0 <|>"
    , "      simp [hc, h.1, h.2]"
    ]

private def quickstartCmd : String :=
  "lakeport init my-app && cd my-app && lakeport dev"

private def checkOutputRow (area summary ruleName : String) : V :=
  <div class="py-2.5">
    <div class="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-0.5">
      <span class="font-mono text-xs text-proved-dark">{"● " ++ area}</span>
      <span class="font-mono text-[11px] text-foam/55">{ruleName}</span>
    </div>
    <div class="mt-0.5 pl-3.5 text-xs text-foam/85">{summary}</div>
  </div>

private def heroBand (s : AppState) : V :=
  let heroCopied := s.copiedKey == some "hero-prompt"
  <section class="water-stage border-b border-stone-800 text-foam">
    <native-view class="water-surface" view="dev.lakeport.site.water" props={[]} />
    <div class="water-scrim" />

    {siteHeader s true}

    <div class="relative z-10 mx-auto max-w-6xl px-6 pb-20 pt-14 sm:px-10 sm:pb-24 sm:pt-20">
      <div class="grid grid-cols-1 items-start gap-12 lg:grid-cols-12 lg:gap-10">
        <div class="lg:col-span-7">
          <h1 class="font-display text-4xl font-semibold tracking-tight text-foam sm:text-5xl sm:leading-[1.08] lg:text-[56px]">
            Apps your agents can prove.
          </h1>

          <p class="mt-6 max-w-xl text-base leading-relaxed text-foam/85 sm:text-lg">
            A Lean 4 framework in development for Web, iOS, Android, macOS, Windows, and Linux. Write screens in <span class="font-mono text-foam">.lp</span> with CSS and express app rules as theorems that Lean checks at build time.
          </p>

          <div class="mt-9 flex flex-wrap items-center gap-4 sm:gap-5">
            <a href={"/docs/introduction"}
              class="cursor-pointer rounded bg-shallows px-5 py-2.5 text-sm font-semibold text-abyss transition hover:bg-shallows-light"
              onClick={UiEvent.nav "/docs/introduction"}
            >Read the docs</a>

            <button
              class="cursor-pointer rounded border border-foam/30 px-5 py-2.5 text-sm font-medium text-foam transition hover:border-shallows hover:text-shallows"
              onClick={UiEvent.copy "hero-prompt" claudePrompt}
            >{if heroCopied then "Copied Claude Code prompt" else "Copy Claude Code prompt"}</button>

            <a href={"/docs/installation"}
              class="cursor-pointer text-sm font-medium text-foam/90 underline decoration-foam/40 underline-offset-4 transition hover:decoration-shallows"
              onClick={UiEvent.nav "/docs/installation"}
            >Install & quickstart</a>
          </div>
        </div>

        <div class="lg:col-span-5">
          <div class="overflow-hidden rounded border border-foam/18 bg-abyss/90">
            <div class="flex items-center justify-between border-b border-foam/12 px-4 py-2.5 font-mono text-xs text-foam/75">
              <span>{"$ lakeport check site"}</span>
              <span class="text-proved-dark">4 rules proved · 0 errors</span>
            </div>

            <div class="divide-y divide-foam/10 px-4 py-1">
              {checkOutputRow "Checkout" "Order can never be charged twice" "Example.Checkout.step_preserves_valid"}
              {checkOutputRow "Routing" "Every internal link maps to a valid screen" "Site.Routes.ofSegments_toSegments"}
              {checkOutputRow "Navigation" "Opening a link closes the mobile menu" "Site.Proofs.navigateToUrl_closes_mobile_nav"}
              {checkOutputRow "Docs" "Heading anchors always produce valid slugs" "LakeportMdx.Laws.slugify_safe"}
            </div>

            <div class="flex flex-wrap items-center justify-between gap-2 border-t border-foam/12 bg-deep/75 px-4 py-3 font-mono text-xs">
              <span class="text-foam/70">Proofs stripped before build · 0 B added to app</span>
              <a href={"/why-lean"}
                class="cursor-pointer text-shallows underline decoration-shallows/40 underline-offset-4 hover:decoration-shallows"
                onClick={UiEvent.nav "/why-lean"}
              >Why Lean</a>
            </div>
          </div>
        </div>
      </div>
    </div>
  </section>

private def workflowSection : V :=
  <section class="border-b border-stone-200 dark:border-stone-800">
    <div class="mx-auto max-w-6xl px-6 py-16 sm:px-10 sm:py-20">
      <div class="max-w-2xl">
        <h2 class="font-display text-3xl font-semibold tracking-tight text-deep sm:text-4xl dark:text-foam">
          You own the product rules. The compiler guards them.
        </h2>
        <p class="mt-4 text-base leading-relaxed text-stone-700 dark:text-foam/80">
          Tests only check whichever examples someone remembered to write. In Lakeport, your state logic and the rules governing it live in Lean 4 beside your views, built to work directly with Claude Code, Codex, Cursor, and Zed.
        </p>
      </div>

      <div class="mt-10 grid grid-cols-1 gap-8 lg:grid-cols-3 lg:gap-0">
        <div class="lg:pr-8">
          <h3 class="font-display text-lg font-semibold tracking-tight text-deep dark:text-foam">
            Describe the rule
          </h3>
          <p class="mt-2.5 text-sm leading-relaxed text-stone-700 dark:text-foam/80">
            State what must stay true across user actions: an order cannot be charged twice, offline drafts survive reconnects, or closing a dialog restores keyboard focus.
          </p>
        </div>

        <div class="border-t border-stone-200 pt-6 lg:border-t-0 lg:border-l lg:px-8 lg:pt-0 dark:border-stone-800">
          <h3 class="font-display text-lg font-semibold tracking-tight text-deep dark:text-foam">
            Your agent writes screens, state, and proofs
          </h3>
          <p class="mt-2.5 text-sm leading-relaxed text-stone-700 dark:text-foam/80">
            Screens are written in <span class="font-mono text-deep dark:text-foam">.lp</span> with standard CSS (or Tailwind via a build plugin) and accessible UI primitives. State updates and proofs live side by side in Lean.
          </p>
        </div>

        <div class="border-t border-stone-200 pt-6 lg:border-t-0 lg:border-l lg:pl-8 lg:pt-0 dark:border-stone-800">
          <h3 class="font-display text-lg font-semibold tracking-tight text-deep dark:text-foam">
            Every edit re-checks rules and hot-reloads
          </h3>
          <p class="mt-2.5 text-sm leading-relaxed text-stone-700 dark:text-foam/80">
            <span class="font-mono text-deep dark:text-foam">lakeport dev</span> reloads stylesheets and app code across web and native. If an edit breaks a rule, the editor extension and MCP server send the exact line and failing proof straight back to your agent.
          </p>
        </div>
      </div>
    </div>
  </section>

private def waterlineSection (s : AppState) : V :=
  let aboveCopied := s.copiedKey == some "code-above"
  let belowCopied := s.copiedKey == some "code-below"
  <section class="border-b border-stone-200 dark:border-stone-800">
    <div class="mx-auto max-w-6xl px-6 py-16 sm:px-10 sm:py-20">
      <div class="flex flex-col justify-between gap-6 lg:flex-row lg:items-end">
        <div class="max-w-2xl">
          <h2 class="font-display text-3xl font-semibold tracking-tight text-deep dark:text-foam">
            Above and below the waterline
          </h2>
          <p class="mt-3 text-sm leading-relaxed text-stone-700 sm:text-base dark:text-foam/80">
            Your UI and state logic sit above the waterline in <span class="font-mono text-deep dark:text-foam">.lp</span> files styled with CSS. Compiler-checked rules sit below it in Lean; your agent maintains the proof steps, you review the short rule at the top, and proofs are stripped before packaging.
          </p>
        </div>

        <div class="flex flex-wrap items-center gap-x-6 gap-y-2">
          <a href={"/docs/pure-core-and-proofs"}
            class="cursor-pointer text-sm font-medium text-lake underline decoration-lake/40 underline-offset-4 hover:decoration-lake dark:text-shallows dark:decoration-shallows/40 dark:hover:decoration-shallows"
            onClick={UiEvent.nav "/docs/pure-core-and-proofs"}
          >Client state & proofs →</a>
          <a href={"/docs/views-and-tsx"}
            class="cursor-pointer text-sm font-medium text-stone-700 underline decoration-stone-300 underline-offset-4 hover:text-deep dark:text-foam/75 dark:decoration-stone-700 dark:hover:text-foam"
            onClick={UiEvent.nav "/docs/views-and-tsx"}
          >Views & .lp syntax →</a>
        </div>
      </div>

      <div class="mt-8 grid grid-cols-1 overflow-hidden rounded border border-stone-200 lg:grid-cols-2 dark:border-stone-800">
        <div class="flex flex-col bg-white text-deep dark:bg-deep dark:text-foam">
          <div class="flex items-center justify-between gap-2 border-b border-stone-200 px-5 py-2.5 font-mono text-xs text-stone-600 dark:border-stone-800 dark:text-stone-300">
            <span>App logic & view · src/Checkout.lp</span>
            <button
              class="cursor-pointer rounded border border-stone-300 px-2.5 py-0.5 text-xs text-deep hover:border-lake dark:border-stone-700 dark:text-foam dark:hover:border-shallows"
              onClick={UiEvent.copy "code-above" aboveWaterlineSrc}
            >{if aboveCopied then "Copied" else "Copy"}</button>
          </div>
          <div class="border-b border-stone-200 bg-stone-50 px-5 py-2 text-xs leading-relaxed text-stone-700 dark:border-stone-800 dark:bg-abyss/40 dark:text-foam/80">
            <span class="font-semibold text-deep dark:text-foam">In plain English:</span>{" "}
            Caps discounts at the subtotal, charges an order once, and renders the Pay button.
          </div>
          <div class="flex-1">
            {highlightedCode "lean" aboveWaterlineSrc false}
          </div>
        </div>

        <div class="flex flex-col border-t-2 border-lake bg-abyss text-foam lg:border-t-0 lg:border-l-2 dark:border-shallows">
          <div class="flex items-center justify-between gap-2 border-b border-foam/12 px-5 py-2.5 font-mono text-xs text-shallows">
            <span>Compiler-checked rule · src/Example/Checkout.lean</span>
            <button
              class="cursor-pointer rounded border border-foam/25 px-2.5 py-0.5 text-xs text-foam hover:border-shallows"
              onClick={UiEvent.copy "code-below" belowWaterlineSrc}
            >{if belowCopied then "Copied" else "Copy"}</button>
          </div>
          <div class="border-b border-foam/12 bg-deep/60 px-5 py-2 text-xs leading-relaxed text-foam/85">
            <span class="font-semibold text-foam">What this proves:</span>{" "}
            No action can push a discount past the subtotal or charge an order more than once.
          </div>
          <div class="flex-1">
            {highlightedCode "lean" belowWaterlineSrc true}
          </div>
          <div class="flex flex-wrap items-center justify-between gap-2 border-t border-foam/12 px-5 py-2.5 font-mono text-xs text-foam/75">
            <span class="text-proved-dark">● Proved · step_preserves_valid</span>
            <span>0 B added to build</span>
          </div>
        </div>
      </div>
    </div>
  </section>

private def targetLine (target surface : String) : V :=
  <div class="flex items-baseline justify-between gap-4 py-2 text-xs">
    <span class="font-display font-semibold text-deep dark:text-foam">{target}</span>
    <span class="text-right font-mono text-stone-600 dark:text-stone-300">{surface}</span>
  </div>

private def cssSpecRow (spec detail : String) : V :=
  <div class="grid grid-cols-1 gap-1 py-3 sm:grid-cols-12 sm:gap-3">
    <span class="font-display text-sm font-semibold text-deep sm:col-span-4 dark:text-foam">{spec}</span>
    <span class="text-xs leading-relaxed text-stone-600 sm:col-span-8 dark:text-stone-300">{detail}</span>
  </div>

private def platformsSection : V :=
  <section class="border-b border-stone-200 dark:border-stone-800">
    <div class="mx-auto max-w-6xl px-6 py-16 sm:px-10 sm:py-20">
      <div class="grid grid-cols-1 gap-10 lg:grid-cols-12 lg:gap-12">
        <div class="lg:col-span-5">
          <h2 class="font-display text-3xl font-semibold tracking-tight text-deep dark:text-foam">
            Standard CSS and native controls
          </h2>
          <p class="mt-4 text-sm leading-relaxed text-stone-700 dark:text-foam/80">
            The five native targets share a CSS and layout engine. Web uses the browser's CSS engine. Lakeport can run your project's Tailwind CLI during the build.
          </p>
          <p class="mt-3 text-sm leading-relaxed text-stone-700 dark:text-foam/80">
            Native hosts mount platform widgets for text editing and expose accessibility semantics through the OS. Apps can also embed custom native views.
          </p>

          <div class="mt-6 divide-y divide-stone-200 border-y border-stone-200 dark:divide-stone-800 dark:border-stone-800">
            {targetLine "Web" "DOM + WebAssembly + SSG"}
            {targetLine "iOS" "UIKit + CoreGraphics + VoiceOver"}
            {targetLine "Android" "Android Views + Skia + TalkBack"}
            {targetLine "macOS" "AppKit + CoreText + VoiceOver"}
            {targetLine "Windows" "Win32 + Direct2D + DirectWrite"}
            {targetLine "Linux" "GTK 4 + Cairo + Pango"}
          </div>

          <div class="mt-5 flex flex-wrap gap-x-6 gap-y-2">
            <a href={"/docs/styling-and-lpcss"}
              class="cursor-pointer text-sm font-medium text-lake underline decoration-lake/40 underline-offset-4 hover:decoration-lake dark:text-shallows dark:decoration-shallows/40 dark:hover:decoration-shallows"
              onClick={UiEvent.nav "/docs/styling-and-lpcss"}
            >CSS engine & Tailwind plugin →</a>
            <a href={"/docs/architecture-overview"}
              class="cursor-pointer text-sm font-medium text-stone-700 underline decoration-stone-300 underline-offset-4 hover:text-deep dark:text-foam/75 dark:decoration-stone-700 dark:hover:text-foam"
              onClick={UiEvent.nav "/docs/architecture-overview"}
            >Architecture overview →</a>
          </div>
        </div>

        <div class="lg:col-span-7">
          <h3 class="pb-3 font-display text-base font-semibold text-deep dark:text-foam">
            Features covered by Lakeport's CSS fixtures
          </h3>
          <div class="divide-y divide-stone-200 border-y border-stone-200 dark:divide-stone-800 dark:border-stone-800">
            {cssSpecRow "Layout" "Flexbox, grid, subgrid, tables, vertical writing modes and ruby"}
            {cssSpecRow "Selectors and containment" "Container queries, @scope, :has(), :lang() and @property"}
            {cssSpecRow "Motion" "Anchor positioning, scroll-driven animations and same-document view transitions"}
            {cssSpecRow "Paint and type" "OKLCH, image sets, SVG references, font palettes and multi-locale hyphenation"}
          </div>
          <p class="mt-3 text-xs leading-relaxed text-stone-600 dark:text-stone-300">
            The visual suites compare selected Linux, Windows and Apple renders with Chrome. The Tailwind fixtures use v4.3.5.
          </p>
        </div>
      </div>
    </div>
  </section>

private def stackColumn (title body docLabel docHref : String) : V :=
  <div class="border-t border-stone-300 pt-5 dark:border-stone-700">
    <h3 class="font-display text-xl font-semibold tracking-tight text-deep dark:text-foam">{title}</h3>
    <p class="mt-3 text-sm leading-relaxed text-stone-700 dark:text-foam/80">{body}</p>
    <div class="mt-4">
      <a href={docHref}
        class="cursor-pointer text-sm font-medium text-lake underline decoration-lake/40 underline-offset-4 hover:decoration-lake dark:text-shallows dark:decoration-shallows/40 dark:hover:decoration-shallows"
        onClick={UiEvent.nav docHref}
      >{docLabel ++ " →"}</a>
    </div>
  </div>

private def appStackSection : V :=
  <section class="border-b border-stone-200 dark:border-stone-800">
    <div class="mx-auto max-w-6xl px-6 py-16 sm:px-10 sm:py-20">
      <div class="max-w-3xl">
        <h2 class="font-display text-3xl font-semibold tracking-tight text-deep sm:text-4xl dark:text-foam">
          Components, 120Hz motion, and native SDKs built in
        </h2>
        <p class="mt-4 text-base leading-relaxed text-stone-700 dark:text-foam/80">
          Lakeport includes unstyled accessible primitives, an optional Tailwind component kit you can copy into your repo, virtualized lists with UI-thread gesture springs, and declarative native dependency management.
        </p>
      </div>

      <div class="mt-10 grid grid-cols-1 gap-10 lg:grid-cols-3">
        {stackColumn
          "Accessible UI primitives & Tailwind kit"
          "Unstyled accessible primitives (Dialog, Popover, Select, Menu, Tabs, Accordion, Toast, Sheet, Command, FocusScope) work with any CSS setup and include compiler-checked focus and state rules. Pass --template tailwind for a 34-component Tailwind kit you own in your repository."
          "Browse all packages"
          "/ecosystem"}

        {stackColumn
          "Virtualized lists & 120Hz gestures"
          "VirtualList and VirtualGrid handle variable item heights, sticky headers, and chat scroll anchoring smoothly at scale. Spring animations and swipe gestures run at 60/120Hz directly on the host UI thread."
          "Explore examples"
          "/showcase"}

        {stackColumn
          "Native dependencies & device plugins"
          "Declare Maven, SwiftPM, and system library dependencies in lakeport.json with lockfile verification and automatic AndroidManifest.xml and Info.plist merging. Includes typed plugins for HTTP, Keychain/SQLite, camera, biometrics, geolocation, haptics, and notifications."
          "Effects, plugins & native SDKs"
          "/docs/effects-and-offline"}
      </div>
    </div>
  </section>

private def commandRow (cmd desc : String) : V :=
  <div class="grid grid-cols-1 gap-1 py-3.5 sm:grid-cols-12 sm:items-baseline sm:gap-4">
    <span class="font-mono text-xs font-semibold text-deep sm:col-span-5 dark:text-shallows">{cmd}</span>
    <span class="text-sm leading-relaxed text-stone-700 sm:col-span-7 dark:text-foam/80">{desc}</span>
  </div>

private def toolingSection : V :=
  <section class="border-b border-stone-200 dark:border-stone-800">
    <div class="mx-auto max-w-6xl px-6 py-16 sm:px-10 sm:py-20">
      <div class="grid grid-cols-1 gap-10 lg:grid-cols-12 lg:gap-12">
        <div class="lg:col-span-5">
          <h2 class="font-display text-3xl font-semibold tracking-tight text-deep dark:text-foam">
            Vite-style build plugins and dedicated editor support
          </h2>
          <p class="mt-4 text-sm leading-relaxed text-stone-700 dark:text-foam/80">
            Configure build plugins, environment variables, path aliases, and dev proxies in <span class="font-mono text-deep dark:text-foam">lakeport.json</span>, with instant stylesheet hot-reloading and live app updates across all six targets.
          </p>
          <p class="mt-3 text-sm leading-relaxed text-stone-700 dark:text-foam/80">
            Official extensions for VS Code, Cursor, and Zed connect <span class="font-mono text-deep dark:text-foam">.lp</span> files straight to the Lean compiler with inline diagnostics, go-to-definition on components, and CSS class completions.
          </p>
          <div class="mt-6 flex flex-col items-start gap-2">
            <a href={"/docs/cli-and-mcp"}
              class="cursor-pointer text-sm font-medium text-lake underline decoration-lake/40 underline-offset-4 hover:decoration-lake dark:text-shallows dark:decoration-shallows/40 dark:hover:decoration-shallows"
              onClick={UiEvent.nav "/docs/cli-and-mcp"}
            >Read: CLI, IDE & MCP reference →</a>
            <a href={"/docs/compiler-and-runtime"}
              class="cursor-pointer text-sm font-medium text-stone-700 underline decoration-stone-300 underline-offset-4 hover:text-deep dark:text-foam/75 dark:decoration-stone-700 dark:hover:text-foam"
              onClick={UiEvent.nav "/docs/compiler-and-runtime"}
            >Read: Compiler pipeline & runtime internals →</a>
          </div>
        </div>

        <div class="lg:col-span-7">
          <div class="border-t border-stone-200 divide-y divide-stone-200 dark:border-stone-800 dark:divide-stone-800">
            {commandRow "lakeport init" "Creates a new starter app (default CSS, mobile, blank, or --template tailwind) with example proofs."}
            {commandRow "lakeport setup" "Installs the pinned Lean compiler, WebAssembly toolchain, and prebuilt runtime caches."}
            {commandRow "lakeport dev" "Runs the local dev server with instant stylesheet reloads, dev proxies, and 6-target live updates."}
            {commandRow "lakeport check" "Type-checks views, validates CSS classes, and verifies every proof across your project."}
            {commandRow "lakeport mcp" "Connects Claude Code, Codex, and Cursor directly to compiler errors and failing proofs."}
            {commandRow "lakeport build <target> --release" "Builds optimized WebAssembly or native app binaries; inspect download sizes with lakeport size."}
          </div>
        </div>
      </div>
    </div>
  </section>

private def manualSection : V :=
  <section class="border-b border-stone-200 dark:border-stone-800">
    <div class="mx-auto max-w-6xl px-6 py-16 sm:px-10 sm:py-20">
      <div class="flex flex-col justify-between gap-4 sm:flex-row sm:items-end">
        <div class="max-w-2xl">
          <h2 class="font-display text-3xl font-semibold tracking-tight text-deep dark:text-foam">
            Four parts, fifteen chapters
          </h2>
          <p class="mt-3 text-sm leading-relaxed text-stone-700 dark:text-foam/80">
            Every chapter below is written in Markdown, compiled into this site, pre-rendered to static HTML, and published for coding agents at <span class="font-mono text-deep dark:text-foam">/llms.txt</span>.
          </p>
        </div>

        <a href={"/docs"}
          class="cursor-pointer self-start text-sm font-medium text-lake underline decoration-lake/40 underline-offset-4 hover:decoration-lake sm:self-auto dark:text-shallows dark:decoration-shallows/40 dark:hover:decoration-shallows"
          onClick={UiEvent.nav "/docs"}
        >Open full index →</a>
      </div>

      <div class="mt-10 grid grid-cols-1 gap-8 md:grid-cols-2 lg:grid-cols-4">
        {sectionsOrder.map fun sec =>
          (<div class="border-t border-stone-300 pt-5 dark:border-stone-700">
            <h3 class="font-display text-base font-semibold text-deep dark:text-foam">
              {sec}
            </h3>
            <div class="mt-3.5 flex flex-col gap-2">
              {(docsInSection sec).map fun d =>
                (<a href={("/docs/" ++ d.slug)}
                  class="cursor-pointer text-left text-sm text-stone-700 transition hover:text-lake dark:text-foam/75 dark:hover:text-shallows"
                  onClick={UiEvent.nav ("/docs/" ++ d.slug)}
                >{d.title}</a> : V)}
            </div>
          </div> : V)}
      </div>
    </div>
  </section>

private def startSection (s : AppState) : V :=
  let promptCopied := s.copiedKey == some "start-prompt"
  let cmdCopied := s.copiedKey == some "start-cmd"
  <section class="mx-auto max-w-6xl px-6 py-16 sm:px-10 sm:py-20">
    <div class="grid grid-cols-1 gap-8 lg:grid-cols-12 lg:gap-12">
      <div class="lg:col-span-4">
        <h2 class="font-display text-3xl font-semibold tracking-tight text-deep dark:text-foam">
          Start in one command
        </h2>
        <p class="mt-3 text-sm leading-relaxed text-stone-700 dark:text-foam/80">
          Create a standard CSS project in one command (or pass <span class="font-mono text-deep dark:text-foam">--template tailwind</span> to include the Tailwind plugin and starter components), or paste the prompt into Claude Code inside an empty directory.
        </p>
        <div class="mt-5 flex flex-wrap gap-5">
          <a href={"/docs/installation"}
            class="cursor-pointer text-sm font-medium text-lake underline decoration-lake/40 underline-offset-4 hover:decoration-lake dark:text-shallows"
            onClick={UiEvent.nav "/docs/installation"}
          >Installation →</a>
          <a href={"/docs/getting-started"}
            class="cursor-pointer text-sm font-medium text-stone-700 underline decoration-stone-300 underline-offset-4 hover:text-deep dark:text-foam/75"
            onClick={UiEvent.nav "/docs/getting-started"}
          >First app →</a>
        </div>
      </div>

      <div class="space-y-4 lg:col-span-8">
        <div class="overflow-hidden rounded border border-stone-200 bg-white dark:border-stone-800 dark:bg-deep">
          <div class="flex items-center justify-between border-b border-stone-200 px-4 py-2.5 dark:border-stone-800">
            <span class="font-mono text-xs text-stone-600 dark:text-stone-300">Quickstart</span>
            <button
              class="cursor-pointer rounded border border-stone-300 px-2.5 py-0.5 font-mono text-xs text-deep hover:border-lake dark:border-stone-700 dark:text-foam dark:hover:border-shallows"
              onClick={UiEvent.copy "start-cmd" quickstartCmd}
            >{if cmdCopied then "Copied" else "Copy"}</button>
          </div>
          <div class="overflow-x-auto px-4 py-3.5 font-mono text-xs text-deep sm:text-sm dark:text-foam/90">
            {"$ " ++ quickstartCmd}
          </div>
        </div>

        <div class="overflow-hidden rounded border border-stone-800 bg-abyss text-foam">
          <div class="flex items-center justify-between border-b border-foam/12 px-4 py-2.5">
            <span class="font-mono text-xs text-foam/70">Claude Code prompt</span>
            <button
              class="cursor-pointer rounded bg-shallows px-3 py-1 text-xs font-semibold text-abyss transition hover:bg-shallows-light"
              onClick={UiEvent.copy "start-prompt" claudePrompt}
            >{if promptCopied then "Copied" else "Copy"}</button>
          </div>
          <p class="px-4 py-4 font-mono text-xs leading-relaxed text-foam/90 sm:text-sm">
            {claudePrompt}
          </p>
        </div>
      </div>
    </div>
  </section>

def homePage (s : AppState) : V :=
  <main>
    {heroBand s}
    {workflowSection}
    {waterlineSection s}
    {platformsSection}
    {appStackSection}
    {toolingSection}
    {manualSection}
    {startSection s}
  </main>

end Site.HomeView
