import LakeportStyle
import LakeportMdx
import Routes
import State
import Components
import docs.CatalogGen
import docs.Registry
set_option synthInstance.maxSize 4096

namespace Site.DocsView
open LakeportStyle LakeportMdx Site Site.Docs Site.Components

abbrev V := StyledView UiEvent Nat

def docsIndexPage : V :=
  <main class="min-h-screen">
    <section class="border-b border-stone-200 dark:border-stone-800">
      <div class="mx-auto max-w-6xl px-6 py-16 sm:px-10 sm:py-20">
        <div class="max-w-3xl">
          <h1 class="font-display text-4xl font-semibold tracking-tight text-deep sm:text-5xl dark:text-foam">
            Check it before it builds.
          </h1>
          <p class="mt-5 text-base leading-relaxed text-stone-700 sm:text-lg dark:text-foam/80">
            Practical guides organized into four parts and fifteen chapters: getting started with a verified local-first app, recommended frontend patterns, built-in SDKs and capabilities, and an architectural reference for contributors working on Lakeport itself.
          </p>
          <div class="mt-8 flex flex-wrap items-center gap-6">
            <a href={"/docs/introduction"}
              class="cursor-pointer rounded bg-lake px-5 py-2.5 text-sm font-semibold text-white transition hover:bg-lake-dark dark:bg-shallows dark:text-abyss dark:hover:bg-shallows-light"
              onClick={UiEvent.nav "/docs/introduction"}
            >Start with Introduction</a>
            <a href={"/docs/getting-started"}
              class="cursor-pointer text-sm font-medium text-deep underline decoration-stone-300 underline-offset-4 transition hover:decoration-lake dark:text-foam dark:decoration-stone-700 dark:hover:decoration-shallows"
              onClick={UiEvent.nav "/docs/getting-started"}
            >Build your first app</a>
            <a href={"/docs/architecture-overview"}
              class="cursor-pointer text-sm font-medium text-deep underline decoration-stone-300 underline-offset-4 transition hover:decoration-lake dark:text-foam dark:decoration-stone-700 dark:hover:decoration-shallows"
              onClick={UiEvent.nav "/docs/architecture-overview"}
            >How Lakeport is built</a>
          </div>
        </div>
      </div>
    </section>

    <section class="mx-auto max-w-6xl px-6 py-14 sm:px-10 sm:py-16">
      <div class="space-y-14">
        {sectionsOrder.map fun sec =>
          (<div class="grid grid-cols-1 gap-6 lg:grid-cols-12 lg:gap-10">
            <div class="lg:col-span-4">
              <h2 class="font-display text-2xl font-semibold tracking-tight text-deep dark:text-foam">
                {sec}
              </h2>
            </div>

            <div class="divide-y divide-stone-200 border-t border-stone-200 lg:col-span-8 lg:border-t-0 dark:divide-stone-800 dark:border-stone-800">
              {(docsInSection sec).map fun d =>
                (<a href={("/docs/" ++ d.slug)}
                  class="group grid w-full cursor-pointer grid-cols-1 gap-1 py-4 text-left sm:grid-cols-12 sm:items-baseline sm:gap-4"
                  onClick={UiEvent.nav ("/docs/" ++ d.slug)}
                >
                  <span class="font-display text-base font-semibold text-deep transition group-hover:text-lake sm:col-span-5 dark:text-foam dark:group-hover:text-shallows">
                    {d.title}
                  </span>
                  <span class="text-sm leading-relaxed text-stone-700 sm:col-span-7 dark:text-foam/75">
                    {d.summary}
                  </span>
                </a> : V)}
            </div>
          </div> : V)}
      </div>
    </section>
  </main>

private def sidebarSection (active : DocSlug) (query : String) (sec : String) : V :=
  let items := (docsInSection sec).filter (matchesDocQuery query)
  if items.isEmpty then
    <span>{""}</span>
  else
    <div class="mb-6">
      <div class="mb-2 text-xs font-semibold text-deep dark:text-foam">
        {sec}
      </div>
      <div class="flex flex-col border-l border-stone-200 dark:border-stone-800">
        {items.map fun d =>
          (if d == active then
            <a href={("/docs/" ++ d.slug)}
              class="-ml-px w-full cursor-pointer border-l-2 border-lake py-1.5 pl-3 text-left text-sm font-medium text-lake dark:border-shallows dark:text-shallows"
              onClick={UiEvent.nav ("/docs/" ++ d.slug)}
            >{d.title}</a>
           else
            <a href={("/docs/" ++ d.slug)}
              class="-ml-px w-full cursor-pointer border-l-2 border-transparent py-1.5 pl-3 text-left text-sm text-stone-700 transition hover:border-stone-300 hover:text-deep dark:text-foam/75 dark:hover:border-stone-700 dark:hover:text-foam"
              onClick={UiEvent.nav ("/docs/" ++ d.slug)}
            >{d.title}</a> : V)}
      </div>
    </div>

private def pagerCard (isNext : Bool) : Option DocSlug → V
  | some target =>
    if isNext then
      <a href={("/docs/" ++ target.slug)}
        class="group flex cursor-pointer flex-col items-end rounded border border-stone-200 p-4 text-right transition hover:border-lake dark:border-stone-800 dark:hover:border-shallows"
        onClick={UiEvent.nav ("/docs/" ++ target.slug)}
      >
        <span class="font-mono text-xs text-stone-600 dark:text-stone-300">{"Next →"}</span>
        <span class="mt-1 font-display text-sm font-semibold text-deep group-hover:text-lake dark:text-foam dark:group-hover:text-shallows">
          {target.title}
        </span>
      </a>
    else
      <a href={("/docs/" ++ target.slug)}
        class="group flex cursor-pointer flex-col items-start rounded border border-stone-200 p-4 text-left transition hover:border-lake dark:border-stone-800 dark:hover:border-shallows"
        onClick={UiEvent.nav ("/docs/" ++ target.slug)}
      >
        <span class="font-mono text-xs text-stone-600 dark:text-stone-300">{"← Previous"}</span>
        <span class="mt-1 font-display text-sm font-semibold text-deep group-hover:text-lake dark:text-foam dark:group-hover:text-shallows">
          {target.title}
        </span>
      </a>
  | none => <div />

def docsArticlePage (s : AppState) (slug : DocSlug) : V :=
  let doc := (s.docCache.refresh (some slug)).get
  let (prevOpt, nextOpt) := neighbors slug
  <div class="mx-auto max-w-7xl px-6 py-10 sm:px-8 lg:py-12">
    <div class="grid grid-cols-1 gap-10 lg:grid-cols-12 lg:gap-8">
      <aside class="hidden lg:col-span-3 lg:block">
        <div class="lg:sticky lg:top-24 lg:max-h-[calc(100vh-7rem)] lg:overflow-y-auto lg:pr-4">
          <div class="mb-6 flex items-center gap-2 rounded border border-stone-300 bg-white px-3 py-2 dark:border-stone-700 dark:bg-deep">
            <input
              class="w-full min-w-0 bg-transparent text-sm text-deep outline-none placeholder:text-stone-600 dark:text-foam dark:placeholder:text-stone-300"
              label="Filter chapters"
              placeholder="Filter chapters..."
              value={s.docsSearch}
              field={1}
            />
            {if s.docsSearch.isEmpty then
              <span>{""}</span>
             else
              <button
                class="cursor-pointer font-mono text-xs text-stone-600 hover:text-deep dark:text-stone-300 dark:hover:text-foam"
                onClick={UiEvent.clearDocsSearch}
              >Clear</button>}
          </div>

          <div class="mb-5">
            <a href={"/docs"}
              class="cursor-pointer font-mono text-xs text-lake hover:underline dark:text-shallows"
              onClick={UiEvent.nav "/docs"}
            >{"← All 15 chapters"}</a>
          </div>

          {sectionsOrder.map (sidebarSection slug s.docsSearch)}
        </div>
      </aside>

      <main class="min-w-0 lg:col-span-7">
        <a href={"/docs"}
          class="mb-5 cursor-pointer font-mono text-xs text-lake hover:underline lg:hidden dark:text-shallows"
          onClick={UiEvent.nav "/docs"}
        >{"← All chapters"}</a>
        <div class="mb-4 flex flex-wrap items-center gap-3 font-mono text-xs text-stone-600 dark:text-stone-300">
          <span class="text-lake dark:text-shallows">{slug.sectionName}</span>
          <span>{"·"}</span>
          <span>{"/docs/" ++ slug.slug}</span>
        </div>

        <div class="min-w-0">
          {renderBlocks (mdxHooks s) doc.blocks}
        </div>

        <nav class="mt-14 grid grid-cols-1 gap-4 border-t border-stone-200 pt-8 sm:grid-cols-2 dark:border-stone-800">
          {pagerCard false prevOpt}
          {pagerCard true nextOpt}
        </nav>
      </main>

      <aside class="hidden lg:col-span-2 lg:block">
        <div class="sticky top-24">
          <div class="text-xs font-semibold text-deep dark:text-foam">
            On this page
          </div>
          <div class="mt-3 space-y-2 border-l border-stone-200 pl-3 dark:border-stone-800">
            {if doc.toc.isEmpty then
              <span class="block text-xs text-stone-600 dark:text-stone-300">Overview</span>
             else
              <div class="space-y-2">
                {doc.toc.map fun item =>
                  (if item.level == 3 then
                    <div class="pl-3 text-xs leading-snug text-stone-600 dark:text-stone-300">{item.title}</div>
                   else
                    <div class="text-xs leading-snug text-stone-600 dark:text-stone-300">{item.title}</div> : V)}
              </div>}
          </div>
        </div>
      </aside>
    </div>
  </div>

end Site.DocsView
