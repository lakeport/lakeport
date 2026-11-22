# create-lakeport

Zero-friction project scaffolder for [Lakeport](https://lakeport.dev) — compiled Lean 4.35 multi-platform applications with verified state laws, Tailwind CSS v4, and `LakeportRouter`.

## Usage

Interactive wizard:
```sh
npx create-lakeport
```

Non-interactive:
```sh
npx create-lakeport my-app --template default --targets web --tailwind --yes
npx create-lakeport my-ui --template shadcn --targets web,desktop --yes
npx create-lakeport my-mobile --template mobile --targets web,android,ios --yes
npx create-lakeport my-minimal --template blank --no-tailwind --yes
```

## Starter Templates

- `default` — `.lp` + Tailwind CSS v4 + `LakeportRouter` + Counter & Todo with proved laws
- `shadcn` — Tailwind CSS v4 + `lakeport-shadcn` semantic design tokens + light/dark mode + proved HMR
- `mobile` — Tabbed mobile shell with safe-area insets, stack navigation, and native plugin scaffold
- `blank` — Minimal `.lp` Counter starter with proved HMR & state transition laws
