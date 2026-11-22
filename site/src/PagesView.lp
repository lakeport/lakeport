import LakeportStyle
import Routes
import State
import Components
set_option synthInstance.maxSize 4096

namespace Site.PagesView
open LakeportStyle Site Site.Components

abbrev V := StyledView UiEvent Nat

private def evidenceRow (label statusText body : String) (tone : String) : V :=
  <div class="grid grid-cols-1 gap-2 py-5 sm:grid-cols-12 sm:items-baseline sm:gap-4">
    <div class="font-display text-sm font-semibold text-deep sm:col-span-3 dark:text-foam">{label}</div>
    {if tone == "proved" then
      <div class="font-mono text-xs text-proved sm:col-span-3 dark:text-proved-dark">{statusText}</div>
     else if tone == "trusted" then
      <div class="font-mono text-xs text-trusted sm:col-span-3 dark:text-trusted-dark">{statusText}</div>
     else if tone == "unknown" then
      <div class="font-mono text-xs text-unknown sm:col-span-3 dark:text-unknown-dark">{statusText}</div>
     else
      <div class="font-mono text-xs text-failed sm:col-span-3 dark:text-failed-dark">{statusText}</div>}
    <div class="text-sm leading-relaxed text-stone-700 sm:col-span-6 dark:text-foam/80">{body}</div>
  </div>

def whyLeanPage : V :=
  <main class="min-h-screen">
    <section class="border-b border-stone-200 dark:border-stone-800">
      <div class="mx-auto max-w-6xl px-6 py-16 sm:px-10 sm:py-20">
        <div class="max-w-3xl">
          <h1 class="font-display text-4xl font-semibold tracking-tight text-deep sm:text-5xl dark:text-foam">
            You do not have to write Lean proofs by hand.
          </h1>
          <p class="mt-5 text-base leading-relaxed text-stone-700 sm:text-lg dark:text-foam/80">
            Your coding agent writes the <span class="font-mono text-deep dark:text-foam">.lp</span> views, CSS styles, state transitions, and proofs. You read the theorem statements to confirm they match your intent, and the Lean kernel checks every reachable state before a web or native build succeeds.
          </p>
        </div>
      </div>
    </section>

    <section class="border-b border-stone-200 dark:border-stone-800">
      <div class="mx-auto max-w-6xl px-6 py-16 sm:px-10 sm:py-20">
        <div class="grid grid-cols-1 gap-10 lg:grid-cols-3">
          <div class="border-t border-stone-300 pt-5 dark:border-stone-700">
            <h2 class="font-display text-xl font-semibold text-deep dark:text-foam">
              Proofs target the executed code
            </h2>
            <p class="mt-3 text-sm leading-relaxed text-stone-700 dark:text-foam/80">
              There is no separate specification file that drifts out of date. Lean proofs refer directly to the state transitions, URL parsers, virtual list indices, and UI state machines compiled into your app.
            </p>
          </div>

          <div class="border-t border-stone-300 pt-5 dark:border-stone-700">
            <h2 class="font-display text-xl font-semibold text-deep dark:text-foam">
              Compiler errors guide your agent
            </h2>
            <p class="mt-3 text-sm leading-relaxed text-stone-700 dark:text-foam/80">
              When an edit breaks a rule or misses a case in an API response, <span class="font-mono text-deep dark:text-foam">lakeport mcp</span> and the editor extension report the exact line and failing proof to Claude Code, Codex, Cursor, or Zed until the rule passes again.
            </p>
          </div>

          <div class="border-t border-stone-300 pt-5 dark:border-stone-700">
            <h2 class="font-display text-xl font-semibold text-deep dark:text-foam">
              Zero bytes of proof code in output
            </h2>
            <p class="mt-3 text-sm leading-relaxed text-stone-700 dark:text-foam/80">
              Lean separates compile-time proofs from runtime code. Proof modules are verified during <span class="font-mono text-deep dark:text-foam">lakeport check</span> and stripped before your WebAssembly or native app is linked.
            </p>
          </div>
        </div>
      </div>
    </section>

    <section class="mx-auto max-w-6xl px-6 py-16 sm:px-10 sm:py-20">
      <div class="grid grid-cols-1 gap-10 lg:grid-cols-12 lg:gap-12">
        <div class="lg:col-span-4">
          <h2 class="font-display text-2xl font-semibold tracking-tight text-deep dark:text-foam">
            Four honest labels for technical claims
          </h2>
          <p class="mt-4 text-sm leading-relaxed text-stone-700 dark:text-foam/80">
            A proof checks your app's state model; it cannot verify remote servers, operating systems, or network links. Lakeport separates compiler-verified claims from trusted runtime boundaries and empirical cross-target checks.
          </p>
          <div class="mt-6 flex flex-col items-start gap-2">
            <button
              class="cursor-pointer text-sm font-medium text-lake underline decoration-lake/40 underline-offset-4 hover:decoration-lake dark:text-shallows"
              onClick={UiEvent.nav "/docs/pure-core-and-proofs"}
            >Read: Client state and proofs →</button>
            <button
              class="cursor-pointer text-sm font-medium text-stone-700 underline decoration-stone-300 underline-offset-4 hover:text-deep dark:text-foam/75"
              onClick={UiEvent.nav "/docs/contributor-guide"}
            >Read: Contributor guide →</button>
          </div>
        </div>

        <div class="divide-y divide-stone-200 border-y border-stone-200 lg:col-span-8 dark:divide-stone-800 dark:border-stone-800">
          {evidenceRow
            "Proved"
            "● Compiler-checked"
            "Checkout charge limits, valid internal route links, virtual list bounds, dialog focus rules, and doc anchor slugs."
            "proved"}
          {evidenceRow
            "Trusted"
            "◐ Outside app proofs"
            "The Lean compiler, shared native CSS/layout and animation engines, platform toolchains, browser DOM, and OS UI toolkits (UIKit, AppKit, Android Views, GTK4, Win32)."
            "trusted"}
          {evidenceRow
            "Unknown"
            "○ Missing evidence"
            "Network availability, third-party APIs, and any behavior without a stated proof or test."
            "unknown"}
          {evidenceRow
            "Failed"
            "× Refuted / broken"
            "Any state change with a counterexample or an unfinished proof rejected by lakeport check."
            "failed"}
        </div>
      </div>
    </section>
  </main>

private def packageRow (name scope role : String) : V :=
  <div class="grid grid-cols-1 gap-2 py-4 sm:grid-cols-12 sm:items-baseline sm:gap-4">
    <div class="font-mono text-sm font-semibold text-deep sm:col-span-3 dark:text-shallows">{name}</div>
    <div class="font-mono text-xs text-stone-600 sm:col-span-3 dark:text-stone-300">{scope}</div>
    <div class="text-sm leading-relaxed text-stone-700 sm:col-span-6 dark:text-foam/80">{role}</div>
  </div>

private def packageGroup (heading : String) (rows : List V) : V :=
  <div class="mt-12 first:mt-0">
    <h2 class="font-display text-xl font-semibold tracking-tight text-deep dark:text-foam">{heading}</h2>
    <div class="mt-4 hidden border-b border-stone-300 pb-2.5 font-mono text-xs text-stone-600 sm:grid sm:grid-cols-12 sm:gap-4 dark:border-stone-700 dark:text-stone-300">
      <span class="sm:col-span-3">Package</span>
      <span class="sm:col-span-3">Targets</span>
      <span class="sm:col-span-6">What it provides</span>
    </div>
    <div class="divide-y divide-stone-200 border-b border-stone-200 dark:divide-stone-800 dark:border-stone-800">
      {rows}
    </div>
  </div>

def ecosystemPage : V :=
  <main class="min-h-screen">
    <section class="border-b border-stone-200 dark:border-stone-800">
      <div class="mx-auto max-w-6xl px-6 py-16 sm:px-10 sm:py-20">
        <div class="max-w-3xl">
          <h1 class="font-display text-4xl font-semibold tracking-tight text-deep sm:text-5xl dark:text-foam">
            UI kits, 120Hz motion, native plugins, and Lean SDKs.
          </h1>
          <p class="mt-5 text-base leading-relaxed text-stone-700 sm:text-lg dark:text-foam/80">
            Lakeport packages are standard Lean dependencies declared in <span class="font-mono text-deep dark:text-foam">lakefile.toml</span> and wired to iOS, Android, and desktop SDKs through <span class="font-mono text-deep dark:text-foam">lakeport.json</span>. Executable code links into your app; proof modules emit zero bytes to the final binary.
          </p>
        </div>
      </div>
    </section>

    <section class="mx-auto max-w-6xl px-6 py-16 sm:px-10 sm:py-20">
      {packageGroup "UI, Styling, Virtualization & Motion"
        [ packageRow "lakeport-style" "All 6 targets" "Core view elements, forms, cross-platform accessibility attributes, and compile-time CSS class checks."
        , packageRow "lakeport-primitives" "All 6 targets" "Unstyled accessible UI primitives for any CSS setup: Dialog, Popover, Select, Menu, Tabs, Accordion, Toast, Sheet, Command, and FocusScope with verified focus and state rules."
        , packageRow "Tailwind UI templates" "All 6 targets · Optional" "34 copy-owned Tailwind components with OKLCH light/dark tokens and a CLI generator, built for projects created with --template tailwind."
        , packageRow "lakeport-virtual" "All 6 targets" "Virtualized lists and grids (variable heights, sticky headers, chat scroll anchoring) plus native stack, tab, sheet, and desktop menu navigation."
        , packageRow "lakeport-native-motion" "iOS, Android, Desktop" "60/120Hz spring animations and swipe gestures running directly on the native platform UI thread."
        ]}

      {packageGroup "Routing, State & Data"
        [ packageRow "lakeport-router" "All 6 targets" "Typed routes with compiler-checked link matching, semantic links, document titles, and static-site pre-rendering."
        , packageRow "lakeport-signals" "All 6 targets" "Fine-grained reactive state updates with minimal recalculation."
        , packageRow "lakeport-effects" "All 6 targets" "Typed side effects (network, storage, timers) with offline retry queues kept separate from pure state logic."
        , packageRow "lakeport-json & xml" "All 6 targets" "JSON and XML parsers, serializers, and typed decoders for exhaustive versioned API unions."
        , packageRow "lakeport-memo & mdx" "All 6 targets" "Memoized derived values and a Markdown/MDX parser with syntax highlighting."
        ]}

      {packageGroup "First-Party Device Plugins"
        [ packageRow "lakeport-plugin-transport" "All 6 targets" "HTTP, SSE, WebSockets, binary and multipart uploads, progress tracking, and cookies."
        , packageRow "lakeport-plugin-storage" "All 6 targets" "OS Keychain/Keystore secure credentials, local SQLite databases, and typed file or key-value storage."
        , packageRow "lakeport-plugin-media-device" "All 6 targets" "Camera capture, audio/video playback, 2D canvas, and embedded WebView adapters."
        , packageRow "lakeport-plugin-device-platform" "All 6 targets" "Runtime permissions, biometrics, geolocation, haptics, share sheets, deep links, and notifications."
        , packageRow "lakeport-plugin-on-device-ai" "All 6 targets" "Typed bridge for local on-device inference runtimes."
        ]}

      {packageGroup "CLI, Build Plugins & Editor Tooling"
        [ packageRow "create-lakeport" "CLI scaffolder" "Project scaffolder (npx create-lakeport) with standard CSS, mobile, blank, and --template tailwind starters."
        , packageRow "lakeport-cli" "CLI & build pipeline" "Vite-style build pipeline, toolchain setup, bundle size reports, SwiftPM and Maven dependency management, 6-target hot reload, and MCP server."
        , packageRow "@lakeport/plugin-tailwind" "Optional build plugin" "First-party build plugin that runs Tailwind CSS during lakeport dev and build with compile-time class validation."
        , packageRow "lakeport-lsp & extensions" "VS Code, Cursor, Zed" "Editor extensions connecting .lp files to the Lean compiler with inline diagnostics, go-to-definition, and CSS class completions."
        ]}

      <div class="mt-12 flex flex-wrap gap-6">
        <button
          class="cursor-pointer text-sm font-medium text-lake underline decoration-lake/40 underline-offset-4 hover:decoration-lake dark:text-shallows"
          onClick={UiEvent.nav "/docs/views-and-tsx"}
        >Views & .lp syntax →</button>
        <button
          class="cursor-pointer text-sm font-medium text-stone-700 underline decoration-stone-300 underline-offset-4 hover:text-deep dark:text-foam/75"
          onClick={UiEvent.nav "/docs/effects-and-offline"}
        >Effects, device plugins & native SDKs →</button>
        <button
          class="cursor-pointer text-sm font-medium text-stone-700 underline decoration-stone-300 underline-offset-4 hover:text-deep dark:text-foam/75"
          onClick={UiEvent.nav "/docs/reservoir-and-bundle-size"}
        >Bundle size & Wasm downloads →</button>
      </div>
    </section>
  </main>

private def showcaseItem (title subtitle body docLabel docHref : String) : V :=
  <div class="grid grid-cols-1 gap-6 py-10 lg:grid-cols-12 lg:gap-10">
    <div class="lg:col-span-4">
      <h2 class="font-display text-2xl font-semibold tracking-tight text-deep dark:text-foam">{title}</h2>
      <div class="mt-2 font-mono text-xs text-stone-600 dark:text-stone-300">{subtitle}</div>
    </div>
    <div class="lg:col-span-8">
      <p class="text-base leading-relaxed text-stone-700 dark:text-foam/80">{body}</p>
      <div class="mt-4">
        <button
          class="cursor-pointer text-sm font-medium text-lake underline decoration-lake/40 underline-offset-4 hover:decoration-lake dark:text-shallows"
          onClick={UiEvent.nav docHref}
        >{docLabel ++ " →"}</button>
      </div>
    </div>
  </div>

def showcasePage : V :=
  <main class="min-h-screen">
    <section class="border-b border-stone-200 dark:border-stone-800">
      <div class="mx-auto max-w-6xl px-6 py-16 sm:px-10 sm:py-20">
        <div class="max-w-3xl">
          <h1 class="font-display text-4xl font-semibold tracking-tight text-deep sm:text-5xl dark:text-foam">
            Real apps across Web, mobile, and desktop.
          </h1>
          <p class="mt-5 text-base leading-relaxed text-stone-700 sm:text-lg dark:text-foam/80">
            Inspect how Lakeport builds this documentation site, verifies W3C CSS pixel parity against Chrome across native platforms, compiles a 34-component Tailwind UI suite via the build plugin, and drives 120Hz virtualized lists.
          </p>
        </div>
      </div>
    </section>

    <section class="mx-auto max-w-6xl px-6 py-8 sm:px-10">
      <div class="divide-y divide-stone-200 dark:divide-stone-800">
        {showcaseItem
          "CSS conformance gallery"
          "Web + iOS, Android, macOS, Windows, Linux · Full Baseline W3C CSS parity"
          "Tests the full 3-browser Baseline W3C CSS surface (subgrid, container queries, @scope, :lang(), anchor positioning, scroll-driven animations, view transitions, ruby layout, COLRv1 color fonts, multi-locale hyphenation, OKLCH relative colors, SVG filter and mask references, 3D transforms, and full Tailwind v4 output), diffed pixel-for-pixel against Chrome across Linux, Windows, and Apple renderers."
          "Read: Styling, CSS engine, and Tailwind plugin"
          "/docs/styling-and-lpcss"}

        {showcaseItem
          "Tailwind component showcase"
          "WebAssembly + Native Desktop · 34 copy-owned components"
          "Exercises the full lakeport-primitives suite paired with 34 copy-owned Tailwind components (Dialog, AlertDialog, Sheet, Popover, DropdownMenu, Select, Tabs, Accordion, Slider, Toast, Command palette, and OKLCH light/dark tokens), running Tailwind CSS through the build plugin across Web and native desktop."
          "Read: Views, components, and .lp syntax"
          "/docs/views-and-tsx"}

        {showcaseItem
          "Motion & virtualized lists"
          "Web + Mobile + Desktop · Virtual lists & 120Hz springs"
          "Demonstrates variable-height VirtualList and VirtualGrid with sticky section headers and chat scroll anchoring, alongside 60/120Hz spring gestures, swipe-back navigation stacks, and draggable sheets running directly on the host UI thread."
          "Read: Architecture overview"
          "/docs/architecture-overview"}

        {showcaseItem
          "Lakeport Chat"
          "Cross-platform messaging · Versioned APIs & offline sync"
          "A multi-screen messaging app using exhaustive API response unions for frontend-first releases, deduplicated offline send queues, and native/web host integration."
          "Read: Versioned contracts at the edge"
          "/docs/versioned-contracts"}

        {showcaseItem
          "lakeport.dev (this site)"
          "20 pre-rendered routes · WebAssembly + Markdown docs"
          "Every page on lakeport.dev, including the 15-chapter manual, is written in .lp and Lean 4, pre-rendered to static HTML at build time, and hydrated into one compiled WebAssembly binary."
          "Read: Routing, typed URLs, and static sites"
          "/docs/routing-and-ssg"}

        {showcaseItem
          "Verified checkout"
          "Interactive state machine · Compiler-checked rules"
          "A minimal order state machine proving that discounts never exceed the subtotal and an order can be charged at most once across every sequence of actions, re-checked by lakeport check on every build."
          "Read: Client state and proofs"
          "/docs/pure-core-and-proofs"}
      </div>
    </section>
  </main>

end Site.PagesView
