import fs from "node:fs";
import path from "node:path";
import { CompletionItem, Hover, Range } from "./types";

// ============================================================================
// Tailwind CSS v4 Color Palette, Scales, & Static Utilities
// ============================================================================

const SHADES = ["50", "100", "200", "300", "400", "500", "600", "700", "800", "900", "950"] as const;

const PALETTE: Record<string, readonly string[]> = {
  slate:   ["#f8fafc", "#f1f5f9", "#e2e8f0", "#cbd5e1", "#94a3b8", "#64748b", "#475569", "#334155", "#1e293b", "#0f172a", "#020617"],
  gray:    ["#f9fafb", "#f3f4f6", "#e5e7eb", "#d1d5db", "#9ca3af", "#6b7280", "#4b5563", "#374151", "#1f2937", "#111827", "#030712"],
  zinc:    ["#fafafa", "#f4f4f5", "#e4e4e7", "#d4d4d8", "#a1a1aa", "#71717a", "#52525b", "#3f3f46", "#27272a", "#18181b", "#09090b"],
  neutral: ["#fafafa", "#f5f5f5", "#e5e5e5", "#d4d4d4", "#a3a3a3", "#737373", "#525252", "#404040", "#262626", "#171717", "#0a0a0a"],
  stone:   ["#fafaf9", "#f5f5f4", "#e7e5e4", "#d6d3d1", "#a8a29e", "#78716c", "#57534e", "#44403c", "#292524", "#1c1917", "#0c0a09"],
  red:     ["#fef2f2", "#fee2e2", "#fecaca", "#fca5a5", "#f87171", "#ef4444", "#dc2626", "#b91c1c", "#991b1b", "#7f1d1d", "#450a0a"],
  orange:  ["#fff7ed", "#ffedd5", "#fed7aa", "#fdba74", "#fb923c", "#f97316", "#ea580c", "#c2410c", "#9a3412", "#7c2d12", "#431407"],
  amber:   ["#fffbeb", "#fef3c7", "#fde68a", "#fcd34d", "#fbbf24", "#f59e0b", "#d97706", "#b45309", "#92400e", "#78350f", "#451a03"],
  yellow:  ["#fefce8", "#fef9c3", "#fef08a", "#fde047", "#facc15", "#eab308", "#ca8a04", "#a16207", "#854d0e", "#713f12", "#422006"],
  lime:    ["#f7fee7", "#ecfccb", "#d9f99d", "#bef264", "#a3e635", "#84cc16", "#65a30d", "#4d7c0f", "#3f6212", "#365314", "#1a2e05"],
  green:   ["#f0fdf4", "#dcfce7", "#bbf7d0", "#86efac", "#4ade80", "#22c55e", "#16a34a", "#15803d", "#166534", "#14532d", "#052e16"],
  emerald: ["#ecfdf5", "#d1fae5", "#a7f3d0", "#6ee7b7", "#34d399", "#10b981", "#059669", "#047857", "#065f46", "#064e3b", "#022c22"],
  teal:    ["#f0fdfa", "#ccfbf1", "#99f6e4", "#5eead4", "#2dd4bf", "#14b8a6", "#0d9488", "#0f766e", "#115e59", "#134e4a", "#042f2e"],
  cyan:    ["#ecfeff", "#cffafe", "#a5f3fc", "#67e8f9", "#22d3ee", "#06b6d4", "#0891b2", "#0e7490", "#155e75", "#164e63", "#083344"],
  sky:     ["#f0f9ff", "#e0f2fe", "#bae6fd", "#7dd3fc", "#38bdf8", "#0ea5e9", "#0284c7", "#0369a1", "#075985", "#0c4a6e", "#082f49"],
  blue:    ["#eff6ff", "#dbeafe", "#bfdbfe", "#93c5fd", "#60a5fa", "#3b82f6", "#2563eb", "#1d4ed8", "#1e40af", "#1e3a8a", "#172554"],
  indigo:  ["#eef2ff", "#e0e7ff", "#c7d2fe", "#a5b4fc", "#818cf8", "#6366f1", "#4f46e5", "#4338ca", "#3730a3", "#312e81", "#1e1b4b"],
  violet:  ["#f5f3ff", "#ede9fe", "#ddd6fe", "#c4b5fd", "#a78bfa", "#8b5cf6", "#7c3aed", "#6d28d9", "#5b21b6", "#4c1d95", "#2e1065"],
  purple:  ["#faf5ff", "#f3e8ff", "#e9d5ff", "#d8b4fe", "#c084fc", "#a855f7", "#9333ea", "#7e22ce", "#6b21a8", "#581c87", "#3b0764"],
  fuchsia: ["#fdf4ff", "#fae8ff", "#f5d0fe", "#f0abfc", "#e879f9", "#d946ef", "#c026d3", "#a21caf", "#86198f", "#701a75", "#4a044e"],
  pink:    ["#fdf2f8", "#fce7f3", "#fbcfe8", "#f9a8d4", "#f472b6", "#ec4899", "#db2777", "#be185d", "#9d174d", "#831843", "#500724"],
  rose:    ["#fff1f2", "#ffe4e6", "#fecdd3", "#fda4af", "#fb7185", "#f43f5e", "#e11d48", "#be123c", "#9f1239", "#881337", "#4c0519"]
};

const FONT_SIZES: Record<string, [string, string]> = {
  xs: ["0.75rem", "1rem"],
  sm: ["0.875rem", "1.25rem"],
  base: ["1rem", "1.5rem"],
  lg: ["1.125rem", "1.75rem"],
  xl: ["1.25rem", "1.75rem"],
  "2xl": ["1.5rem", "2rem"],
  "3xl": ["1.875rem", "2.25rem"],
  "4xl": ["2.25rem", "2.5rem"],
  "5xl": ["3rem", "1"],
  "6xl": ["3.75rem", "1"]
};

const FONT_WEIGHTS: Record<string, string> = {
  thin: "100", extralight: "200", light: "300", normal: "400",
  medium: "500", semibold: "600", bold: "700", extrabold: "800", black: "900"
};

const RADII: Record<string, string> = {
  none: "0px", xs: "0.125rem", sm: "0.25rem", "": "0.25rem",
  md: "0.375rem", lg: "0.5rem", xl: "0.75rem", "2xl": "1rem", "3xl": "1.5rem", full: "9999px"
};

const SHADOWS: Record<string, string> = {
  "2xs": "0 1px rgb(0 0 0 / 0.05)",
  xs: "0 1px 2px 0 rgb(0 0 0 / 0.05)",
  sm: "0 1px 3px 0 rgb(0 0 0 / 0.1), 0 1px 2px -1px rgb(0 0 0 / 0.1)",
  "": "0 1px 3px 0 rgb(0 0 0 / 0.1), 0 1px 2px -1px rgb(0 0 0 / 0.1)",
  md: "0 4px 6px -1px rgb(0 0 0 / 0.1), 0 2px 4px -2px rgb(0 0 0 / 0.1)",
  lg: "0 10px 15px -3px rgb(0 0 0 / 0.1), 0 4px 6px -4px rgb(0 0 0 / 0.1)",
  xl: "0 20px 25px -5px rgb(0 0 0 / 0.1), 0 8px 10px -6px rgb(0 0 0 / 0.1)",
  "2xl": "0 25px 50px -12px rgb(0 0 0 / 0.25)",
  none: "0 0 #0000"
};

const MAX_WIDTHS: Record<string, string> = {
  xs: "20rem", sm: "24rem", md: "28rem", lg: "32rem", xl: "36rem",
  "2xl": "42rem", "3xl": "48rem", "4xl": "56rem", "5xl": "64rem",
  "6xl": "72rem", "7xl": "80rem", full: "100%", none: "none",
  min: "min-content", max: "max-content", fit: "fit-content", prose: "65ch"
};

const STATIC_UTILITIES: Record<string, Array<[string, string]>> = {
  // Display & Layout
  block: [["display", "block"]],
  "inline-block": [["display", "inline-block"]],
  inline: [["display", "inline"]],
  flex: [["display", "flex"]],
  "inline-flex": [["display", "inline-flex"]],
  grid: [["display", "grid"]],
  "inline-grid": [["display", "inline-grid"]],
  hidden: [["display", "none"]],
  // Flex
  "flex-row": [["flex-direction", "row"]],
  "flex-row-reverse": [["flex-direction", "row-reverse"]],
  "flex-col": [["flex-direction", "column"]],
  "flex-col-reverse": [["flex-direction", "column-reverse"]],
  "flex-wrap": [["flex-wrap", "wrap"]],
  "flex-nowrap": [["flex-wrap", "nowrap"]],
  "flex-1": [["flex", "1 1 0%"]],
  "flex-auto": [["flex", "1 1 auto"]],
  "flex-initial": [["flex", "0 1 auto"]],
  "flex-none": [["flex", "none"]],
  grow: [["flex-grow", "1"]],
  "grow-0": [["flex-grow", "0"]],
  shrink: [["flex-shrink", "1"]],
  "shrink-0": [["flex-shrink", "0"]],
  // Alignment
  "items-start": [["align-items", "flex-start"]],
  "items-end": [["align-items", "flex-end"]],
  "items-center": [["align-items", "center"]],
  "items-baseline": [["align-items", "baseline"]],
  "items-stretch": [["align-items", "stretch"]],
  "justify-start": [["justify-content", "flex-start"]],
  "justify-end": [["justify-content", "flex-end"]],
  "justify-center": [["justify-content", "center"]],
  "justify-between": [["justify-content", "space-between"]],
  "justify-around": [["justify-content", "space-around"]],
  "justify-evenly": [["justify-content", "space-evenly"]],
  "self-auto": [["align-self", "auto"]],
  "self-start": [["align-self", "flex-start"]],
  "self-center": [["align-self", "center"]],
  "self-end": [["align-self", "flex-end"]],
  "self-stretch": [["align-self", "stretch"]],
  // Position
  static: [["position", "static"]],
  fixed: [["position", "fixed"]],
  absolute: [["position", "absolute"]],
  relative: [["position", "relative"]],
  sticky: [["position", "sticky"]],
  "inset-0": [["inset", "0px"]],
  "inset-x-0": [["left", "0px"], ["right", "0px"]],
  "inset-y-0": [["top", "0px"], ["bottom", "0px"]],
  // Sizing shortcuts
  "w-full": [["width", "100%"]],
  "w-screen": [["width", "100vw"]],
  "w-auto": [["width", "auto"]],
  "w-fit": [["width", "fit-content"]],
  "h-full": [["height", "100%"]],
  "h-screen": [["height", "100vh"]],
  "h-auto": [["height", "auto"]],
  "h-fit": [["height", "fit-content"]],
  "min-h-screen": [["min-height", "100vh"]],
  "min-h-full": [["min-height", "100%"]],
  "min-h-0": [["min-height", "0px"]],
  "min-w-0": [["min-width", "0px"]],
  "min-w-full": [["min-width", "100%"]],
  "mx-auto": [["margin-left", "auto"], ["margin-right", "auto"]],
  // Overflow
  "overflow-auto": [["overflow", "auto"]],
  "overflow-hidden": [["overflow", "hidden"]],
  "overflow-visible": [["overflow", "visible"]],
  "overflow-scroll": [["overflow", "scroll"]],
  "overflow-x-auto": [["overflow-x", "auto"]],
  "overflow-y-auto": [["overflow-y", "auto"]],
  // Typography
  "text-left": [["text-align", "left"]],
  "text-center": [["text-align", "center"]],
  "text-right": [["text-align", "right"]],
  uppercase: [["text-transform", "uppercase"]],
  lowercase: [["text-transform", "lowercase"]],
  capitalize: [["text-transform", "capitalize"]],
  underline: [["text-decoration-line", "underline"]],
  "line-through": [["text-decoration-line", "line-through"]],
  "no-underline": [["text-decoration-line", "none"]],
  italic: [["font-style", "italic"]],
  truncate: [["overflow", "hidden"], ["text-overflow", "ellipsis"], ["white-space", "nowrap"]],
  "whitespace-nowrap": [["white-space", "nowrap"]],
  "whitespace-pre": [["white-space", "pre"]],
  "whitespace-pre-wrap": [["white-space", "pre-wrap"]],
  "font-sans": [["font-family", "ui-sans-serif, system-ui, sans-serif"]],
  "font-serif": [["font-family", "ui-serif, Georgia, serif"]],
  "font-mono": [["font-family", "ui-monospace, SFMono-Regular, Menlo, monospace"]],
  // Borders & Rings
  border: [["border-width", "1px"]],
  "border-0": [["border-width", "0px"]],
  "border-2": [["border-width", "2px"]],
  "border-4": [["border-width", "4px"]],
  "border-t": [["border-top-width", "1px"]],
  "border-b": [["border-bottom-width", "1px"]],
  "border-l": [["border-left-width", "1px"]],
  "border-r": [["border-right-width", "1px"]],
  ring: [["box-shadow", "0 0 0 3px var(--tw-ring-color, rgb(59 130 246 / 0.5))"]],
  "ring-0": [["box-shadow", "0 0 0 0px var(--tw-ring-color)"]],
  "ring-1": [["box-shadow", "0 0 0 1px var(--tw-ring-color)"]],
  "ring-2": [["box-shadow", "0 0 0 2px var(--tw-ring-color)"]],
  "ring-4": [["box-shadow", "0 0 0 4px var(--tw-ring-color)"]],
  // Gradients (Tailwind v4 + v3)
  "bg-none": [["background-image", "none"]],
  "bg-radial": [["background-image", "radial-gradient(in oklab, var(--tw-gradient-stops))"]],
  // Transitions & Animations
  transition: [
    ["transition-property", "color, background-color, border-color, text-decoration-color, fill, stroke, opacity, box-shadow, transform"],
    ["transition-timing-function", "cubic-bezier(0.4, 0, 0.2, 1)"],
    ["transition-duration", "150ms"]
  ],
  "transition-all": [
    ["transition-property", "all"],
    ["transition-timing-function", "cubic-bezier(0.4, 0, 0.2, 1)"],
    ["transition-duration", "150ms"]
  ],
  "transition-colors": [
    ["transition-property", "color, background-color, border-color, text-decoration-color, fill, stroke"],
    ["transition-timing-function", "cubic-bezier(0.4, 0, 0.2, 1)"],
    ["transition-duration", "150ms"]
  ],
  "transition-opacity": [["transition-property", "opacity"], ["transition-duration", "150ms"]],
  "transition-transform": [["transition-property", "transform"], ["transition-duration", "150ms"]],
  "transition-none": [["transition-property", "none"]],
  "animate-spin": [["animation", "spin 1s linear infinite"]],
  "animate-ping": [["animation", "ping 1s cubic-bezier(0, 0, 0.2, 1) infinite"]],
  "animate-pulse": [["animation", "pulse 2s cubic-bezier(0.4, 0, 0.6, 1) infinite"]],
  "animate-bounce": [["animation", "bounce 1s infinite"]],
  // Interactivity & Misc
  "cursor-pointer": [["cursor", "pointer"]],
  "cursor-default": [["cursor", "default"]],
  "cursor-not-allowed": [["cursor", "not-allowed"]],
  "select-none": [["user-select", "none"]],
  "select-text": [["user-select", "text"]],
  "pointer-events-none": [["pointer-events", "none"]],
  "pointer-events-auto": [["pointer-events", "auto"]],
  "sr-only": [
    ["position", "absolute"], ["width", "1px"], ["height", "1px"], ["padding", "0px"],
    ["margin", "-1px"], ["overflow", "hidden"], ["white-space", "nowrap"], ["border-width", "0px"]
  ],
  "aspect-square": [["aspect-ratio", "1 / 1"]],
  "aspect-video": [["aspect-ratio", "16 / 9"]],
  "aspect-auto": [["aspect-ratio", "auto"]]
};

const GRADIENT_DIRS: Record<string, string> = {
  t: "to top", tr: "to top right", r: "to right", br: "to bottom right",
  b: "to bottom", bl: "to bottom left", l: "to left", tl: "to top left"
};

const VARIANT_DESCRIPTIONS: Record<string, string> = {
  hover: "&:hover",
  focus: "&:focus",
  "focus-visible": "&:focus-visible",
  active: "&:active",
  disabled: "&:disabled",
  dark: "@media (prefers-color-scheme: dark) / [data-theme=\"dark\"]",
  sm: "@media (width >= 40rem)",
  md: "@media (width >= 48rem)",
  lg: "@media (width >= 64rem)",
  xl: "@media (width >= 80rem)",
  "2xl": "@media (width >= 96rem)",
  "group-hover": ".group:hover &"
};

// ============================================================================
// Project Global Stylesheet Scanner
// ============================================================================

export interface ProjectCssInfo {
  classes: Map<string, string>; // className -> preview CSS snippet or file source
  themeColors: Map<string, string>; // color name -> CSS value
}

export function loadProjectCss(projectRoot: string): ProjectCssInfo {
  const classes = new Map<string, string>();
  const themeColors = new Map<string, string>();

  const candidates: string[] = [];
  const lakefile = path.join(projectRoot, "lakefile.toml");
  if (fs.existsSync(lakefile)) {
    try {
      const toml = fs.readFileSync(lakefile, "utf8");
      const m = /^\s*css\s*=\s*"([^"]+)"/m.exec(toml);
      if (m) candidates.push(path.resolve(projectRoot, m[1]));
    } catch {
      // ignore
    }
  }
  candidates.push(path.join(projectRoot, "src", "app.css"), path.join(projectRoot, "app.css"));

  const visited = new Set<string>();
  for (const file of candidates) {
    if (visited.has(file) || !fs.existsSync(file)) continue;
    visited.add(file);
    try {
      const text = fs.readFileSync(file, "utf8");
      const clean = text.replace(/\/\*[\s\S]*?\*\//g, " ");
      // Extract `@theme` `--color-foo: ...;`
      const themeRe = /--color-([A-Za-z0-9_-]+)\s*:\s*([^;]+);/g;
      let tm: RegExpExecArray | null;
      while ((tm = themeRe.exec(clean)) !== null) {
        themeColors.set(tm[1], tm[2].trim());
      }
      // Extract `.class-name { ... }`
      const ruleRe = /\.([A-Za-z_][A-Za-z0-9_-]*)(?:[^{]*)\{([^}]*)\}/g;
      let rm: RegExpExecArray | null;
      while ((rm = ruleRe.exec(clean)) !== null) {
        const cls = rm[1];
        const body = rm[2].trim().replace(/\s+/g, " ");
        if (!classes.has(cls)) {
          classes.set(cls, body.length > 120 ? body.slice(0, 120) + "…" : body);
        }
      }
    } catch {
      // ignore
    }
  }
  return { classes, themeColors };
}

// ============================================================================
// Tailwind v4 Resolution & CSS Expansion
// ============================================================================

function parseSpacing(raw: string, allowAuto = false, negative = false): { css: string; pxHint?: string } | null {
  if (raw === "px") return { css: negative ? "-1px" : "1px" };
  if (allowAuto && raw === "auto") return { css: "auto" };
  if (raw === "full") return { css: negative ? "-100%" : "100%" };
  if (raw === "screen") return { css: "100vw" };
  if (raw.startsWith("[") && raw.endsWith("]")) {
    const inner = raw.slice(1, -1).replace(/_/g, " ");
    return { css: negative ? `calc(${inner} * -1)` : inner };
  }
  const fracM = /^(\d+)\/(\d+)$/.exec(raw);
  if (fracM) {
    const num = Number(fracM[1]);
    const den = Number(fracM[2]);
    if (den > 0) {
      const pct = Number(((num / den) * 100).toFixed(4));
      return { css: `${negative ? "-" : ""}${pct}%` };
    }
  }
  const stepM = /^(\d+)(?:\.(0|5))?$/.exec(raw);
  if (stepM) {
    const n = Number(stepM[1]) + (stepM[2] === "5" ? 0.5 : 0);
    if (n === 0) return { css: "0px" };
    const rem = n * 0.25;
    const px = n * 4;
    return { css: `${negative ? "-" : ""}${rem}rem`, pxHint: `${negative ? "-" : ""}${px}px` };
  }
  return null;
}

function resolveColor(raw: string, themeColors?: Map<string, string>): { css: string; hex?: string } | null {
  let colorName = raw;
  let opacity: string | null = null;
  const slashIdx = raw.indexOf("/");
  if (slashIdx !== -1) {
    colorName = raw.slice(0, slashIdx);
    const opStr = raw.slice(slashIdx + 1);
    if (/^\d+$/.test(opStr)) {
      opacity = `${Number(opStr)}%`;
    } else if (opStr.startsWith("[") && opStr.endsWith("]")) {
      opacity = opStr.slice(1, -1);
    } else {
      return null;
    }
  }

  let baseHex: string | null = null;
  const builtinMatch = /^([a-z]+)-(\d+)$/.exec(colorName);
  if (colorName === "white") baseHex = "#ffffff";
  else if (colorName === "black") baseHex = "#000000";
  else if (colorName === "transparent") return { css: "transparent" };
  else if (colorName === "current") return { css: "currentColor" };
  else if (colorName === "inherit") return { css: "inherit" };
  else if (builtinMatch && PALETTE[builtinMatch[1]]) {
    const idx = SHADES.indexOf(builtinMatch[2] as (typeof SHADES)[number]);
    if (idx !== -1) baseHex = PALETTE[builtinMatch[1]][idx];
  } else if (themeColors?.has(colorName)) {
    const val = themeColors.get(colorName)!;
    return {
      css: opacity ? `color-mix(in oklab, var(--color-${colorName}) ${opacity}, transparent)` : `var(--color-${colorName}) /* ${val} */`,
      hex: val.startsWith("#") ? val : undefined
    };
  } else if (colorName.startsWith("[") && colorName.endsWith("]")) {
    const inner = colorName.slice(1, -1);
    return {
      css: opacity ? `color-mix(in oklab, ${inner} ${opacity}, transparent)` : inner,
      hex: inner.startsWith("#") ? inner : undefined
    };
  }

  if (!baseHex) return null;
  if (opacity) {
    return {
      css: `color-mix(in oklab, ${baseHex} ${opacity}, transparent)`,
      hex: baseHex
    };
  }
  return { css: baseHex, hex: baseHex };
}

function splitVariants(token: string): { variants: string[]; base: string } {
  const variants: string[] = [];
  let bracketDepth = 0;
  let start = 0;
  for (let i = 0; i < token.length; i++) {
    const ch = token[i];
    if (ch === "[") bracketDepth++;
    else if (ch === "]") bracketDepth = Math.max(0, bracketDepth - 1);
    else if (ch === ":" && bracketDepth === 0) {
      variants.push(token.slice(start, i));
      start = i + 1;
    }
  }
  return { variants, base: token.slice(start) };
}

export interface TailwindExpansion {
  token: string;
  variants: string[];
  decls: Array<[string, string]>;
  pxHint?: string;
  colorHex?: string;
  fromProjectCss?: boolean;
}

export function expandTailwindToken(token: string, projectCss?: ProjectCssInfo): TailwindExpansion | null {
  if (!token) return null;
  const { variants, base } = splitVariants(token);

  if (STATIC_UTILITIES[base]) {
    return { token, variants, decls: STATIC_UTILITIES[base] };
  }

  const neg = base.startsWith("-");
  const body = neg ? base.slice(1) : base;

  // Spacing utilities (padding / margin / gap / inset / sizing / translate)
  const spacingMap: Array<[string, string[], boolean]> = [
    ["px-", ["padding-left", "padding-right"], false],
    ["py-", ["padding-top", "padding-bottom"], false],
    ["pt-", ["padding-top"], false],
    ["pr-", ["padding-right"], false],
    ["pb-", ["padding-bottom"], false],
    ["pl-", ["padding-left"], false],
    ["p-", ["padding"], false],
    ["mx-", ["margin-left", "margin-right"], true],
    ["my-", ["margin-top", "margin-bottom"], true],
    ["mt-", ["margin-top"], true],
    ["mr-", ["margin-right"], true],
    ["mb-", ["margin-bottom"], true],
    ["ml-", ["margin-left"], true],
    ["m-", ["margin"], true],
    ["gap-x-", ["column-gap"], false],
    ["gap-y-", ["row-gap"], false],
    ["gap-", ["gap"], false],
    ["w-", ["width"], true],
    ["h-", ["height"], true],
    ["size-", ["width", "height"], false],
    ["min-w-", ["min-width"], false],
    ["min-h-", ["min-height"], false],
    ["max-h-", ["max-height"], false],
    ["inset-x-", ["left", "right"], true],
    ["inset-y-", ["top", "bottom"], true],
    ["inset-", ["inset"], true],
    ["top-", ["top"], true],
    ["right-", ["right"], true],
    ["bottom-", ["bottom"], true],
    ["left-", ["left"], true]
  ];
  for (const [pref, props, allowAuto] of spacingMap) {
    if (body.startsWith(pref)) {
      if (neg && (pref.startsWith("p") || pref.startsWith("w-") || pref.startsWith("h-") || pref.startsWith("gap"))) {
        return null;
      }
      const sp = parseSpacing(body.slice(pref.length), allowAuto, neg);
      if (sp) {
        return {
          token,
          variants,
          decls: props.map((p) => [p, sp.css]),
          pxHint: sp.pxHint
        };
      }
    }
  }

  // max-w-*
  if (!neg && base.startsWith("max-w-")) {
    const rest = base.slice(6);
    if (MAX_WIDTHS[rest]) return { token, variants, decls: [["max-width", MAX_WIDTHS[rest]]] };
    const sp = parseSpacing(rest);
    if (sp) return { token, variants, decls: [["max-width", sp.css]], pxHint: sp.pxHint };
  }

  // grid-cols-* / col-span-*
  if (!neg && base.startsWith("grid-cols-")) {
    const rest = base.slice(10);
    if (/^\d+$/.test(rest)) {
      return { token, variants, decls: [["grid-template-columns", `repeat(${rest}, minmax(0, 1fr))`]] };
    }
  }
  if (!neg && base.startsWith("col-span-")) {
    const rest = base.slice(9);
    if (rest === "full") return { token, variants, decls: [["grid-column", "1 / -1"]] };
    if (/^\d+$/.test(rest)) return { token, variants, decls: [["grid-column", `span ${rest} / span ${rest}`]] };
  }

  // Gradients: Tailwind v4 `bg-linear-to-*` & v3 `bg-gradient-to-*`
  if (!neg && (base.startsWith("bg-linear-to-") || base.startsWith("bg-gradient-to-"))) {
    const dir = base.startsWith("bg-linear-to-") ? base.slice(13) : base.slice(15);
    if (GRADIENT_DIRS[dir]) {
      return {
        token,
        variants,
        decls: [["background-image", `linear-gradient(${GRADIENT_DIRS[dir]}, var(--tw-gradient-stops))`]]
      };
    }
  }
  for (const stop of ["from-", "via-", "to-"] as const) {
    if (!neg && base.startsWith(stop)) {
      const col = resolveColor(base.slice(stop.length), projectCss?.themeColors);
      if (col) {
        return {
          token,
          variants,
          decls: [[`--tw-gradient-${stop.slice(0, -1)}`, col.css]],
          colorHex: col.hex
        };
      }
    }
  }

  // Font size & text color (`text-*`)
  if (!neg && base.startsWith("text-")) {
    const rest = base.slice(5);
    if (FONT_SIZES[rest]) {
      const [fsz, lh] = FONT_SIZES[rest];
      return { token, variants, decls: [["font-size", fsz], ["line-height", lh]] };
    }
    const col = resolveColor(rest, projectCss?.themeColors);
    if (col) return { token, variants, decls: [["color", col.css]], colorHex: col.hex };
  }

  // Font weight (`font-*`)
  if (!neg && base.startsWith("font-")) {
    const rest = base.slice(5);
    if (FONT_WEIGHTS[rest]) return { token, variants, decls: [["font-weight", FONT_WEIGHTS[rest]]] };
  }

  // Background color (`bg-*`)
  if (!neg && base.startsWith("bg-")) {
    const col = resolveColor(base.slice(3), projectCss?.themeColors);
    if (col) return { token, variants, decls: [["background-color", col.css]], colorHex: col.hex };
  }

  // Border color (`border-*`)
  if (!neg && base.startsWith("border-")) {
    const col = resolveColor(base.slice(7), projectCss?.themeColors);
    if (col) return { token, variants, decls: [["border-color", col.css]], colorHex: col.hex };
  }

  // Ring color (`ring-*`)
  if (!neg && base.startsWith("ring-")) {
    const col = resolveColor(base.slice(5), projectCss?.themeColors);
    if (col) return { token, variants, decls: [["--tw-ring-color", col.css]], colorHex: col.hex };
  }

  // Border radius (`rounded`, `rounded-*`)
  if (!neg && (base === "rounded" || base.startsWith("rounded-"))) {
    const rest = base === "rounded" ? "" : base.slice(8);
    if (RADII[rest] !== undefined) return { token, variants, decls: [["border-radius", RADII[rest]]] };
    const sideM = /^(tl|tr|bl|br|t|b|l|r)(?:-(.+))?$/.exec(rest);
    if (sideM) {
      const val = RADII[sideM[2] ?? ""];
      if (val !== undefined) return { token, variants, decls: [["border-radius", val]] };
    }
  }

  // Shadow (`shadow`, `shadow-*`)
  if (!neg && (base === "shadow" || base.startsWith("shadow-"))) {
    const rest = base === "shadow" ? "" : base.slice(7);
    if (SHADOWS[rest] !== undefined) return { token, variants, decls: [["box-shadow", SHADOWS[rest]]] };
  }

  // Transforms: translate-x/y, rotate, scale
  if (body.startsWith("translate-x-")) {
    const sp = parseSpacing(body.slice(12), false, neg);
    if (sp) return { token, variants, decls: [["translate", `${sp.css} 0`]], pxHint: sp.pxHint };
  }
  if (body.startsWith("translate-y-")) {
    const sp = parseSpacing(body.slice(12), false, neg);
    if (sp) return { token, variants, decls: [["translate", `0 ${sp.css}`]], pxHint: sp.pxHint };
  }
  if (body.startsWith("rotate-")) {
    const deg = body.slice(7);
    if (/^\d+$/.test(deg)) return { token, variants, decls: [["rotate", `${neg ? "-" : ""}${deg}deg`]] };
  }
  if (body.startsWith("scale-")) {
    const pct = body.slice(6);
    if (/^\d+$/.test(pct)) return { token, variants, decls: [["scale", `${pct}%`]] };
  }

  // Opacity & Z-index
  if (!neg && base.startsWith("opacity-")) {
    const v = base.slice(8);
    if (/^\d+$/.test(v)) return { token, variants, decls: [["opacity", `${Number(v) / 100}`]] };
  }
  if (body.startsWith("z-")) {
    const v = body.slice(2);
    if (v === "auto" || /^\d+$/.test(v)) return { token, variants, decls: [["z-index", `${neg ? "-" : ""}${v}`]] };
  }

  // Duration
  if (!neg && base.startsWith("duration-")) {
    const v = base.slice(9);
    if (/^\d+$/.test(v)) return { token, variants, decls: [["transition-duration", `${v}ms`]] };
  }

  // Fallback: custom project CSS class from `[lakeport].css`
  if (variants.length === 0 && projectCss?.classes.has(token)) {
    const rawBody = projectCss.classes.get(token)!;
    const decls: Array<[string, string]> = rawBody
      .split(";")
      .map((s) => s.trim())
      .filter(Boolean)
      .map((d) => {
        const idx = d.indexOf(":");
        return idx === -1 ? [d, ""] : [d.slice(0, idx).trim(), d.slice(idx + 1).trim()];
      });
    return { token, variants: [], decls, fromProjectCss: true };
  }

  return null;
}

export function buildTailwindHover(token: string, range: Range, projectCss?: ProjectCssInfo): Hover | null {
  const exp = expandTailwindToken(token, projectCss);
  if (!exp) return null;

  const selector = `.${token.replace(/([:/\[\]])/g, "\\$1")}`;
  const bodyLines = exp.decls.map(([prop, val]) => {
    const comment = exp.pxHint ? ` /* ${exp.pxHint} */` : "";
    return `  ${prop}: ${val};${comment}`;
  });

  let cssBlock = `${selector} {\n${bodyLines.join("\n")}\n}`;
  if (exp.variants.length > 0) {
    const header = exp.variants
      .map((v) => VARIANT_DESCRIPTIONS[v] ?? (v.startsWith("data-[") ? `&[data-${v.slice(6, -1)}]` : `&:${v}`))
      .join(" → ");
    cssBlock = `/* ${header} */\n${cssBlock}`;
  }

  const badge = exp.fromProjectCss ? "Lakeport Project CSS" : "Tailwind CSS v4";
  const colorLine = exp.colorHex ? `\n\nColor: \`${exp.colorHex}\`` : "";
  return {
    range,
    contents: {
      kind: "markdown",
      value: `**${badge}** \`${token}\`\n\n\`\`\`css\n${cssBlock}\n\`\`\`${colorLine}`
    }
  };
}

// ============================================================================
// Tailwind CSS v4 Completions
// ============================================================================

const COMMON_SPACING_STEPS = ["0", "0.5", "1", "1.5", "2", "2.5", "3", "4", "5", "6", "8", "10", "12", "16", "20", "24", "32", "48", "64", "full", "auto"];

let cachedBaseCatalog: Array<{ label: string; detail: string; kind: number }> | null = null;

function getBaseCatalog(): Array<{ label: string; detail: string; kind: number }> {
  if (cachedBaseCatalog) return cachedBaseCatalog;
  const items: Array<{ label: string; detail: string; kind: number }> = [];

  // Static utilities
  for (const [k, decls] of Object.entries(STATIC_UTILITIES)) {
    items.push({
      label: k,
      detail: decls.map(([p, v]) => `${p}: ${v}`).join("; "),
      kind: 21 // Constant
    });
  }

  // Font sizes & weights
  for (const [k, [fsz, lh]] of Object.entries(FONT_SIZES)) {
    items.push({ label: `text-${k}`, detail: `font-size: ${fsz}; line-height: ${lh}`, kind: 21 });
  }
  for (const [k, w] of Object.entries(FONT_WEIGHTS)) {
    items.push({ label: `font-${k}`, detail: `font-weight: ${w}`, kind: 21 });
  }

  // Radii & shadows
  for (const [k, v] of Object.entries(RADII)) {
    items.push({ label: k ? `rounded-${k}` : "rounded", detail: `border-radius: ${v}`, kind: 21 });
  }
  for (const [k, v] of Object.entries(SHADOWS)) {
    items.push({ label: k ? `shadow-${k}` : "shadow", detail: `box-shadow: ${v}`, kind: 21 });
  }

  // Gradients (Tailwind v4 `bg-linear-to-*`)
  for (const [dir, cssDir] of Object.entries(GRADIENT_DIRS)) {
    items.push({ label: `bg-linear-to-${dir}`, detail: `linear-gradient(${cssDir}, var(--tw-gradient-stops))`, kind: 21 });
  }

  // Spacing shortcuts
  const spPrefixes: Array<[string, string]> = [
    ["p-", "padding"], ["px-", "padding-inline"], ["py-", "padding-block"],
    ["pt-", "padding-top"], ["pr-", "padding-right"], ["pb-", "padding-bottom"], ["pl-", "padding-left"],
    ["m-", "margin"], ["mx-", "margin-inline"], ["my-", "margin-block"],
    ["mt-", "margin-top"], ["mr-", "margin-right"], ["mb-", "margin-bottom"], ["ml-", "margin-left"],
    ["gap-", "gap"], ["w-", "width"], ["h-", "height"], ["size-", "width & height"]
  ];
  for (const [pref, prop] of spPrefixes) {
    for (const step of COMMON_SPACING_STEPS) {
      if (step === "auto" && !(pref.startsWith("m") || pref === "w-" || pref === "h-")) continue;
      if (step === "full" && !(pref === "w-" || pref === "h-" || pref === "size-")) continue;
      const sp = parseSpacing(step, true, false);
      if (sp) {
        items.push({
          label: `${pref}${step}`,
          detail: `${prop}: ${sp.css}${sp.pxHint ? ` (${sp.pxHint})` : ""}`,
          kind: 21
        });
      }
    }
  }

  // Grid cols & max-w
  for (let n = 1; n <= 12; n++) {
    items.push({ label: `grid-cols-${n}`, detail: `grid-template-columns: repeat(${n}, minmax(0, 1fr))`, kind: 21 });
  }
  for (const [k, v] of Object.entries(MAX_WIDTHS)) {
    items.push({ label: `max-w-${k}`, detail: `max-width: ${v}`, kind: 21 });
  }

  // Color utilities (bg-, text-, border-, ring-, from-, via-, to-)
  const colorPrefixes: Array<[string, string]> = [
    ["bg-", "background-color"],
    ["text-", "color"],
    ["border-", "border-color"],
    ["ring-", "--tw-ring-color"],
    ["from-", "--tw-gradient-from"],
    ["to-", "--tw-gradient-to"]
  ];
  for (const [pref, prop] of colorPrefixes) {
    items.push({ label: `${pref}white`, detail: `${prop}: #ffffff`, kind: 16 });
    items.push({ label: `${pref}black`, detail: `${prop}: #000000`, kind: 16 });
    items.push({ label: `${pref}transparent`, detail: `${prop}: transparent`, kind: 16 });
    for (const [fam, hexes] of Object.entries(PALETTE)) {
      for (let i = 0; i < SHADES.length; i++) {
        items.push({
          label: `${pref}${fam}-${SHADES[i]}`,
          detail: `${prop}: ${hexes[i]}`,
          kind: 16 // Color
        });
      }
    }
  }

  // Variants
  for (const [v, desc] of Object.entries(VARIANT_DESCRIPTIONS)) {
    items.push({ label: `${v}:`, detail: desc, kind: 14 /* Keyword */ });
  }

  cachedBaseCatalog = items;
  return items;
}

export function completeTailwind(
  prefix: string,
  replaceRange: Range,
  projectCss?: ProjectCssInfo,
  limit = 60
): CompletionItem[] {
  const { variants, base } = splitVariants(prefix);
  const variantPrefix = variants.length > 0 ? variants.join(":") + ":" : "";
  const lowerBase = base.toLowerCase();
  const out: CompletionItem[] = [];

  // 1. Project CSS classes first (when no variants)
  if (variants.length === 0 && projectCss) {
    for (const [cls, body] of projectCss.classes.entries()) {
      if (cls.toLowerCase().startsWith(lowerBase) || (lowerBase.length > 0 && cls.toLowerCase().includes(lowerBase))) {
        out.push({
          label: cls,
          kind: 16,
          detail: `project CSS: ${body}`,
          sortText: cls.toLowerCase().startsWith(lowerBase) ? `0_${cls}` : `1_${cls}`,
          textEdit: { range: replaceRange, newText: cls }
        });
      }
    }
    for (const [colName, val] of projectCss.themeColors.entries()) {
      for (const pref of ["bg-", "text-", "border-", "ring-"]) {
        const cand = `${pref}${colName}`;
        if (cand.startsWith(lowerBase)) {
          out.push({
            label: cand,
            kind: 16,
            detail: `@theme --color-${colName}: ${val}`,
            sortText: `0_${cand}`,
            textEdit: { range: replaceRange, newText: cand }
          });
        }
      }
    }
  }

  // 2. Tailwind v4 catalog
  const catalog = getBaseCatalog();
  const starts: CompletionItem[] = [];
  const contains: CompletionItem[] = [];

  for (const entry of catalog) {
    const full = variantPrefix + entry.label;
    const lblLower = entry.label.toLowerCase();
    if (lowerBase.length === 0 || lblLower.startsWith(lowerBase)) {
      starts.push({
        label: full,
        kind: entry.kind,
        detail: entry.detail,
        sortText: `1_${full}`,
        textEdit: { range: replaceRange, newText: full }
      });
    } else if (lblLower.includes(lowerBase)) {
      contains.push({
        label: full,
        kind: entry.kind,
        detail: entry.detail,
        sortText: `2_${full}`,
        textEdit: { range: replaceRange, newText: full }
      });
    }
    if (starts.length >= limit) break;
  }

  return [...out, ...starts, ...contains].slice(0, limit);
}
