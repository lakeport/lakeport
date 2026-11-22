import LakeportRouter
import Routes
import GalleryData
import_css HeaderCss from "./Header.css"
/-!
# `Views.Header` — Sticky Gallery Header, Search Filter, Theme & Ahem Toggles, & 14-Section Nav
-/
namespace Views
open LakeportStyle LakeportRouter Routes GalleryData

abbrev GV := StyledView GalleryEvent GalleryField

def Header (s : GalleryState) : GV :=
  let cur := s.router.activeRoute
  <header class={HeaderCss.header}>
    <div class={HeaderCss.topRow}>
      <div class={HeaderCss.brandGroup}>
        <button class={HeaderCss.menuBtn} onClick={.toggleDrawer}>☰ Sections</button>
        <div class={HeaderCss.logoMark}>CSS</div>
        <div class={HeaderCss.brandText}>
          <h1 class={HeaderCss.title}>Lakeport CSS Conformance Gallery</h1>
          <p class={HeaderCss.subtitle}>
            {suiteCaseLabel} conformance cases · {targetCount} Native &amp; Web targets · {canaryCount} W3C red-occlusion canaries · LawfulUrlCodec ✓
          </p>
        </div>
      </div>

      <div class={HeaderCss.controlsRight}>
        <div class={HeaderCss.searchWrap}>
          <input class={HeaderCss.searchInput}
                 label="Filter CSS conformance suite"
                 placeholder="Filter categories or CSS rules…"
                 value={s.searchQuery}
                 field={.search} />
          {showIf (s.searchQuery != "")
            <button class="btn-action" onClick={.clearSearch}>Clear</button>}
        </div>
        <button class="btn-action" data-active={s.ahemMode} onClick={.toggleAhemMode}>
          {if s.ahemMode then "Ahem Metrics: ON" else "Ahem Metrics: OFF"}
        </button>
        <button class="btn-action" data-active={s.theme != .system} onClick={.cycleTheme}>
          {s.theme.label}
        </button>
        <span class="pill-badge">{suiteCaseLabel} / {suiteCaseLabel} Conformance Cases</span>
        <span class="pill-badge">{targetCount} Native &amp; Web Targets</span>
      </div>
    </div>

    <div class={HeaderCss.navRow}>
      <nav class={HeaderCss.tabStrip}>
        {GalleryRoute.all.map fun r =>
          (<button key={r.code}
                   class={HeaderCss.tabPill}
                   data-active={cur == r}
                   onClick={.goTo r}>
            {r.label}
          </button> : KeyedView GalleryEvent GalleryField)}
      </nav>
      <span class={HeaderCss.urlBadge}>{s.router.currentUrl routeCodec}</span>
    </div>
  </header>

end Views
