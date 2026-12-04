<div align="center">
  <br />
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./public/images/logo-primary-warm.png" />
    <source media="(prefers-color-scheme: light)" srcset="./public/images/logo-primary-dark.png" />
    <img alt="ANATTA" src="./public/images/logo-primary-dark.png" width="220" />
  </picture>

  <br /><br />

  **ANATTA (아낫따) — Fashion Design Studio & Editorial Storefront**

  *an(아니다) + attā(자아) · 고정된 자아는 없다*

  <br />

  [![Live Site](https://img.shields.io/badge/Live_Demo-anatta--studio.pages.dev-201c1a?style=flat-square)](https://anatta-studio.pages.dev)
  [![React](https://img.shields.io/badge/React-19-5f5854?style=flat-square&logo=react&logoColor=f3ece2)](https://react.dev)
  [![TypeScript](https://img.shields.io/badge/TypeScript-5.9-786b61?style=flat-square&logo=typescript&logoColor=f3ece2)](https://www.typescriptlang.org)
  [![Vite](https://img.shields.io/badge/Vite-7-bab2ac?style=flat-square&logo=vite&logoColor=201c1a)](https://vite.dev)
  [![Cloudflare Pages](https://img.shields.io/badge/Hosted_on-Cloudflare_Pages-201c1a?style=flat-square&logo=cloudflarepages&logoColor=f3ece2)](https://anatta-studio.pages.dev)

</div>

---

## Brand Philosophy

> **ANATTA** : 팔리어로 무아(無我). `an`(아니다) + `attā`(자아) = 고정된 자아는 없다.
>
> 브랜드 철학 전체를 이름 하나로 압축하고자 함. 브랜드 이름을 옷으로 번역하면, **같은 옷이지만 매번 다른 모습이 된다**는 의미를 가질 수 있음.

> *ANATTA (Pāli for non-self): `an` (not) + `attā` (self) — there is no fixed self. Translated into garments, the same piece takes on a different silhouette and expression each time it is worn.*

---

## Visual Identity

### Color Palette

| Token | Hex | Role |
| :--- | :---: | :--- |
| **Warm Ivory** | `#f3ece2` | Primary canvas & editorial background |
| **Charcoal Black** | `#201c1a` | Primary typography & high-contrast surfaces |
| **Warm Grey** | `#bab2ac` | Secondary metadata & muted accents |
| **Deep Taupe** | `#786b61` | Subtle earth-tone detail & interactive states |
| **Charcoal Grey** | `#5f5854` | Body copy & secondary labels |
| **Drawer Black** | `#0b0a09` | Slide-over navigation drawer |

### Typography
- **Base UI & Editorial**: `Garet` (`400 Book`, `800 Heavy`) + `Noto Sans KR`
- **Collection Mark (`impermance`)**: `Relationship of Melodrame` (`400`)

---

## Key Features

- **Full-Bleed Editorial Home** — Clean full-viewport hero photography, clickable category panels (`OUTWEAR`, `TOPS`, `DRESS`), archive campaign band (`26 WINTER [impermance]`), and brand philosophy banner.
- **Multi-Depth Black Navigation Drawer** — Smooth horizontal slide-over navigation (`PRODUCT` → categories → subcategories) with hover-reveal chevrons and crimson `impermance` collection highlight.
- **Borderless 3-Column Catalog & Archive** — Category/subcategory navigation tabs, price sorting, product detail galleries with size/color selection, and year-filtered lookbook archive.
- **Animated Dual-Circle Editorial Cursor** — Two warm-ivory orbs with smooth lerp trailing physics, interactive hover/press feedback, `mix-blend-mode: difference` contrast adaptation, and `prefers-reduced-motion` support.
- **Adaptive Dark/Light Favicon** — Browser tab icon automatically switches between charcoal (`logo-secondary-dark.png`) and warm ivory (`logo-secondary-warm.png`) based on system color scheme.
- **Persistent Client Store** — Cart drawer, live search overlay, currency (`KRW` / `USD`) & language (`KR` / `EN`) switcher, and member session persisted in `localStorage`.

---

## Project Structure

```text
ANATTA/
├── public/
│   ├── _redirects            # SPA fallback routing for Cloudflare Pages
│   ├── fonts/                # Local Garet & Relationship of Melodrame fonts
│   └── images/               # Brand wordmarks, hero photography, product plates
├── src/
│   ├── __tests__/            # Vitest + Testing Library integration suite (22 tests)
│   ├── components/           # Header, MenuDrawer, CartDrawer, SearchOverlay, CustomCursor
│   ├── data/                 # Brand tokens & product/archive catalog data
│   ├── pages/                # Home, ProductList, ProductDetail, Archive, Brand, Notice, etc.
│   ├── styles/               # tokens.css & site.css
│   ├── App.tsx               # Routes, layout shell, footer & dynamic favicon sync
│   └── store.tsx             # Global storefront state (cart, locale, overlays)
└── vite.config.ts
```

---

## Getting Started

```bash
# Install dependencies
npm install

# Start local development server
npm run dev

# Typecheck & run test suite
npm run typecheck
npm test

# Build for production
npm run build
```

---

## Live Deployment

Hosted on **Cloudflare Pages**: [https://anatta-studio.pages.dev](https://anatta-studio.pages.dev)

---

<div align="center">
  <sub>© ANATTA STUDIO · Daegu, South Korea</sub>
</div>
