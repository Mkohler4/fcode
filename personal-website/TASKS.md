# Markus Kohler — personal homepage

Build the retro‑editorial homepage in `design-reference.html` as a real
Next.js app. Open `design-reference.html` in a browser first — that is the
exact target. It's a warm, print‑magazine look: cream paper, dark "ink"
sidebar, a rust‑red accent, an amber highlight, Georgia serif for reading and
Courier New for labels, hard offset shadows and 45° stripe placeholders.

**Stack:** Next.js (App Router) · plain JS (no TypeScript) · Tailwind v4
(CSS‑first `@theme` tokens in `app/globals.css`, no `tailwind.config.js`) ·
SCSS for the patterns Tailwind is awkward at (diagonal stripes, hard shadows,
link hovers).

**How to work each task in fcode:** pin the task, tap the file chip to open it
(a `(new)` file opens as a draft), press the **⌨️ Type out task** button and
type the greyed‑in change, then **Done — next step**. Run a task's command by
tapping its ▶ pill.

## Design tokens (use these exact values)

Reach for these everywhere so the whole site stays consistent:

- Paper / background: `#f6f1e6`  ·  Ink (near‑black brown): `#1c1712`
- Rust (primary accent): `#b23a2e`  ·  Amber (highlight): `#d98a29`
- Muted tan (meta text): `#8a7f66`
- Sidebar text: `#f3ecdd` (bright), `#e8e0cf`, `#cfc6b4` (nav); sidebar rule `#332c23`; button border `#6a6152`
- Body text: `#241f18` (main), `#3a352b`, `#5c5344`; light hairline `#d8cdb5`
- Stripe pair: `#e4dac2` / `#efe7d4`  ·  Code chip bg `#efe7d4`  ·  Counter digit bg `#0d0a07`
- Fonts: `Georgia, 'Times New Roman', serif` (reading) and `'Courier New', monospace` (labels/meta)
- Motifs: 2px solid ink borders; hard shadow `5px 5px 0 #1c1712` (cards) / `4px 4px 0` (project cards); section eyebrow like `01 — ABOUT` in rust monospace above a big serif `<h2>`.

---

## Phase S — Setup & design system

- [ ] S-1 — Scaffold the Next.js app + Sass
  Goal: create a JS + Tailwind + App Router Next.js project *in this folder*
  without clobbering `TASKS.md` / `design-reference.html`, then add Sass.
  Why: `create-next-app` gives a correct, bootable baseline (layout, page,
  globals, PostCSS/Tailwind wiring) in one shot — far better than hand‑writing
  boilerplate. Scaffolding in a temp dir and copying in keeps your task files
  in place. Sass is a one‑package add for the `.scss` we'll write later.
  Files:
    - package.json — proof the scaffold landed here
  Commands:
    - `TMP=$(mktemp -d) && npx create-next-app@latest "$TMP/site" --js --tailwind --app --eslint --no-src-dir --import-alias "@/*" --use-npm --yes && cp -R "$TMP/site/." . && rm -rf "$TMP"`
    - `npm install -D sass`
    - `npm run dev`
  Steps:
    - [ ] run create-next-app into a temp dir and copy it in → `TMP=$(mktemp -d) && npx create-next-app@latest "$TMP/site" --js --tailwind --app --eslint --no-src-dir --import-alias "@/*" --use-npm --yes && cp -R "$TMP/site/." . && rm -rf "$TMP"`
    - [ ] add Sass → `npm install -D sass`
    - [ ] boot it and open http://localhost:3000 → `npm run dev`
  Done when:
    - [ ] `package.json` exists here with `next`, `react`, `tailwindcss`, and `sass`
    - [ ] `npm run dev` serves the default page with no errors

- [ ] S-2 — Palette & fonts as Tailwind theme tokens
  Goal: replace `app/globals.css` with Tailwind's import plus a `@theme` block
  that registers every design token as a named color/font, and set the page
  defaults (cream background, ink text, Georgia).
  Why: defining the palette once as tokens (`--color-paper`, `--color-ink`,
  `--color-rust`, `--color-amber`, `--color-tan`, plus font vars) lets every
  component use `bg-paper text-ink font-serif` instead of hex literals, so the
  look stays consistent and easy to retune. Tailwind v4 is CSS‑first, so this
  lives in `globals.css` — there is no `tailwind.config.js`.
  Files:
    - app/globals.css — Tailwind import + `@theme` tokens + base body styles
  Steps:
    - [ ] keep `@import "tailwindcss";` at the top
    - [ ] add a `@theme` block mapping the tokens: `--color-paper:#f6f1e6; --color-ink:#1c1712; --color-rust:#b23a2e; --color-amber:#d98a29; --color-tan:#8a7f66; --color-hairline:#d8cdb5;` and font tokens `--font-serif: Georgia,'Times New Roman',serif; --font-mono:'Courier New',monospace;`
    - [ ] set `body` to `background:#f6f1e6; color:#241f18;` and `font-family:var(--font-serif)`; reset `* { box-sizing:border-box; }`
  Done when:
    - [ ] utilities like `bg-paper`, `text-rust`, `font-mono` resolve in a component
    - [ ] the page background is cream and text is dark brown serif

- [ ] S-3 — SCSS pattern layer (stripes, hard shadow, hovers)
  Goal: add a global SCSS file with reusable classes for the motifs Tailwind
  can't express cleanly, and import it once.
  Why: the diagonal stripe placeholders, the hard offset "sticker" shadows,
  and the link/card hover shifts repeat across the whole design. A small SCSS
  file with a `@mixin stripes($a,$b,$w)` and classes (`.stripes`, `.stripes-sm`,
  `.hard-shadow`, `.hover-lift`, `.nav-link`) keeps the JSX clean and the
  effects in one place.
  Files:
    - app/patterns.scss — mixins + `.stripes` / `.hard-shadow` / hover classes
  Steps:
    - [ ] add `@mixin stripes($a,$b,$w){ background-image:repeating-linear-gradient(45deg,$a 0 #{$w},$b #{$w} #{$w*2}); }`
    - [ ] `.stripes{ @include stripes(#e4dac2,#efe7d4,11px);} .stripes-sm{ @include stripes(#e4dac2,#efe7d4,10px);}`
    - [ ] `.hard-shadow{ box-shadow:5px 5px 0 #1c1712; transition:box-shadow .12s; } .hard-shadow:hover{ box-shadow:2px 2px 0 #b23a2e; }`
    - [ ] `.nav-link{ color:#cfc6b4; } .nav-link:hover{ color:#d98a29; }` and a `.card-shadow{ box-shadow:4px 4px 0 #1c1712; }`
    - [ ] import it in `app/layout.js` with `import "./patterns.scss";`
  Done when:
    - [ ] a `<div className="stripes">` shows the diagonal cream stripes
    - [ ] a `.hard-shadow` box shows the offset shadow and shifts red on hover

- [ ] S-4 — Root layout: metadata, fonts, page frame
  Goal: rewrite `app/layout.js` to set the site metadata, import the global
  styles, and wrap children in the cream, full‑height flex column.
  Why: the layout is the one place SEO title/description and the base page
  frame belong, so every route inherits them. The homepage is a single
  full‑height column (banner on top, content filling the rest).
  Files:
    - app/layout.js — metadata + `<html>/<body>` frame importing globals + patterns
  Steps:
    - [ ] `export const metadata = { title: "Markus Kohler — Developer Advocate", description: "Developer Advocate. Real-time systems at PubNub & AI agents at Blocks.ai." }`
    - [ ] import `./globals.css` and `./patterns.scss`
    - [ ] body wraps `{children}` in `<div className="min-h-screen flex flex-col bg-paper text-ink font-serif">`
  Done when:
    - [ ] the browser tab title reads "Markus Kohler — Developer Advocate"
    - [ ] the page fills the viewport height with the cream background

---

## Phase L — Page shell

- [ ] L-1 — Section heading component
  Goal: a small reusable header used by every content section: a rust
  monospace eyebrow (e.g. `01 — ABOUT`) above a large serif `<h2>` with an
  `id` for anchor links.
  Why: sections 01–07 all share this exact header treatment. One component
  keeps them identical and lets the sidebar nav (`#about`, `#videos`, …) jump
  to each `id`.
  Files:
    - components/SectionHeading.jsx — props: `number`, `label`, `title`, `id`
  Steps:
    - [ ] wrapper `div` with `border-bottom:2px solid #1c1712` and bottom padding/margin
    - [ ] eyebrow `<div className="font-mono text-rust text-xs tracking-widest">{number} — {label}</div>`
    - [ ] `<h2 id={id} className="font-serif font-bold text-3xl text-ink">{title}</h2>` with `scroll-margin-top`
  Done when:
    - [ ] `<SectionHeading number="01" label="ABOUT" title="A quick introduction" id="about"/>` renders the eyebrow + heading
    - [ ] clicking a `#about` link scrolls the heading into view

- [ ] L-2 — Banner (hero) component
  Goal: build the 260px striped banner with a centered image placeholder and
  two corner badges.
  Why: it's the first thing visitors see and sets the whole tone. Matching the
  reference (stripes, 3px ink bottom border, badges) is a good, gradeable test
  of translating a design faithfully.
  Files:
    - components/Banner.jsx — striped hero with placeholder + corner badges
  Steps:
    - [ ] outer: `relative w-full h-[260px] stripes` with `border-bottom:3px solid #1c1712`, centered content
    - [ ] centered placeholder text in tan monospace: `[ banner.jpg ]` / `1000×260 — hero / on stage photo`
    - [ ] bottom‑left badge: ink bg, amber uppercase monospace `PubNub • Blocks.ai`
    - [ ] top‑right badge: rust bg, cream uppercase monospace `Developer Advocate`
  Done when:
    - [ ] the banner shows diagonal stripes with both corner badges
    - [ ] it spans full width and is 260px tall with the ink bottom border

- [ ] L-3 — Sidebar component
  Goal: the dark left column: "Personal Home Page" eyebrow, big serif
  `Markus / Kohler`, a rust divider, the tagline, the 01–07 nav, and the four
  social buttons. (Visitor counter comes in P‑1.)
  Why: the sidebar is the navigation and identity of the site. Its dark‑on‑cream
  contrast is the design's signature; the nav anchors must match the section
  `id`s from L‑1.
  Files:
    - components/Sidebar.jsx — identity + nav + social buttons
  Steps:
    - [ ] container `bg-ink text-[#f3ecdd] p-[34px_28px]` sized `flex:1 1 260px; min-width:240px`
    - [ ] amber eyebrow `Personal Home Page`; serif bold 38px `Markus`<br/>`Kohler`; a `64x5` rust bar
    - [ ] tagline in `#e8e0cf`: `Developer Advocate.` / `Real-time systems at PubNub & AI agents at Blocks.ai.`
    - [ ] `<nav>` of 7 `.nav-link` anchors `01 — About … 07 — Contact` → `#about`,`#videos`,`#talks`,`#blog`,`#projects`,`#now`,`#contact`, each with a `#332c23` bottom rule
    - [ ] four bordered social buttons (GitHub, YouTube, Twitter, LinkedIn), border `#6a6152`, hover fills rust
  Done when:
    - [ ] the sidebar matches the reference dark column with all 7 nav items
    - [ ] each nav link turns amber on hover and jumps to its section

- [ ] L-4 — Home page skeleton
  Goal: assemble `app/page.js` as Banner + a two‑column row (Sidebar + a
  `<main>` content column) so the frame renders before sections are filled in.
  Why: locking the responsive two‑column layout early (sidebar `1 1 260px`,
  content `3 1 480px`, wrapping on narrow screens) means each section just
  drops into `<main>` afterward.
  Files:
    - app/page.js — `<Banner/>` then a flex row of `<Sidebar/>` + `<main>`
  Steps:
    - [ ] import and render `<Banner/>`
    - [ ] a `flex flex-wrap` row: `<Sidebar/>` and `<main className="flex-[3_1_480px] min-w-[300px] p-[40px_42px_44px]">`
    - [ ] drop a temporary `<SectionHeading number="01" label="ABOUT" title="A quick introduction" id="about"/>` in `<main>` as a smoke test
  Done when:
    - [ ] the homepage shows banner + dark sidebar + content column
    - [ ] the columns stack on a narrow window and sit side‑by‑side when wide

---

## Phase C — Content sections (each drops into `<main>`)

- [ ] C-1 — About section (with drop cap)
  Goal: the About block — SectionHeading `01 — ABOUT` + two serif paragraphs,
  the first opening with a large rust drop‑cap `I`.
  Why: it's the intro copy and the drop cap is a signature editorial flourish
  (float‑left, ~70px, rust). Good test of typographic detail.
  Files:
    - components/sections/About.jsx
  Steps:
    - [ ] `<SectionHeading number="01" label="ABOUT" title="A quick introduction" id="about"/>`
    - [ ] paragraph 1 with a floated drop‑cap span (`float:left; font-size:70px; color:#b23a2e`) then the intro copy from the reference (PubNub / Blocks.ai)
    - [ ] paragraph 2 with the inline `console.log` `<code>` chip (bg `#efe7d4`, border `#d8cdb5`)
  Done when:
    - [ ] the drop cap floats left of the first paragraph
    - [ ] both paragraphs read at 18px/1.65 in `#241f18`

- [ ] C-2 — Video card component
  Goal: a reusable YouTube‑style card: striped 16:9 thumb with a rust play
  circle and a duration chip, then title + views/date, wrapped in a hard‑shadow
  bordered link.
  Why: the Videos grid repeats this four times; a `VideoCard` prop component
  (`title`, `views`, `age`, `duration`) keeps them consistent and the grid tiny.
  Files:
    - components/VideoCard.jsx — props: title, views, age, duration
  Steps:
    - [ ] outer `<a>` with `border:2px solid #1c1712; background:#f6f1e6` and class `hard-shadow`
    - [ ] thumb: `relative aspect-video stripes-sm` with a 54px rust play circle + a `duration` chip bottom‑right (ink bg, cream mono)
    - [ ] caption: serif bold 17px title; tan mono `{views} views / {age}`
  Done when:
    - [ ] a card shows the striped thumb, play circle, and duration
    - [ ] hovering shifts the shadow to rust (`.hard-shadow:hover`)

- [ ] C-3 — Videos section
  Goal: SectionHeading `02 — VIDEOS` with a rust "Subscribe ▶" button, then a
  2‑column grid of four `VideoCard`s from a local data array.
  Why: shows list→component rendering. Keep the four sample videos from the
  reference so it matches at a glance.
  Files:
    - components/sections/Videos.jsx
  Steps:
    - [ ] header row: `<SectionHeading number="02" label="VIDEOS" title="Watch on YouTube" id="videos"/>` + a rust `Subscribe ▶` button
    - [ ] a `const videos = [...]` array (4 items: title, views, age, duration) matching the reference
    - [ ] `grid grid-cols-2 gap-[18px]` mapping `videos` → `<VideoCard/>`
  Done when:
    - [ ] four video cards render in a 2×2 grid
    - [ ] the grid collapses to one column on a narrow screen

- [ ] C-4 — Talks section
  Goal: SectionHeading `03 — TALKS & APPEARANCES` + a table of talks (date in
  rust mono, bold title, muted description) with hairline row borders.
  Why: demonstrates a semantic `<table>` styled to the design (not a div grid),
  using the four talks from the reference.
  Files:
    - components/sections/Talks.jsx
  Steps:
    - [ ] `<SectionHeading number="03" label="TALKS & APPEARANCES" title="Where I've been on stage" id="talks"/>`
    - [ ] a `const talks = [...]` array (date, title, blurb) from the reference
    - [ ] `<table>` with `border-collapse`; each row: rust mono date cell + a cell with bold title `<br/>` muted `#5c5344` blurb, `#d8cdb5` bottom border
  Done when:
    - [ ] four talk rows render with dates in rust monospace
    - [ ] rows are separated by light hairline borders

- [ ] C-5 — Blog section
  Goal: SectionHeading `04 — FROM THE BLOG` + a list of posts, each a bold
  underlined serif title (underline turns rust on hover) with a tan mono
  date / read‑time line.
  Why: another list pattern; the hover underline color shift reuses the SCSS
  hover idea and matches the reference's link treatment.
  Files:
    - components/sections/Blog.jsx
  Steps:
    - [ ] `<SectionHeading number="04" label="FROM THE BLOG" title="Things I've written" id="blog"/>`
    - [ ] a `const posts = [...]` array (title, date, readTime) from the reference (4 posts)
    - [ ] `<ul>` (no bullets) mapping posts → title link (`border-bottom:2px solid #d8cdb5`, hover rust) + tan mono meta; hairline between items
  Done when:
    - [ ] four posts render with titles and date / read‑time
    - [ ] a title's underline turns rust on hover

- [ ] C-6 — Projects section
  Goal: SectionHeading `05 — PROJECTS & OPEN SOURCE` + a 2‑column grid of
  bordered project cards (mono `/ name`, description, `★ stars / language`)
  with the smaller `4px` hard shadow.
  Why: mirrors the Videos grid with a different card, reinforcing the
  component + data pattern; uses the four repos from the reference.
  Files:
    - components/sections/Projects.jsx
  Steps:
    - [ ] `<SectionHeading number="05" label="PROJECTS & OPEN SOURCE" title="Stuff I've built" id="projects"/>`
    - [ ] a `const projects = [...]` array (name, desc, stars, lang) from the reference
    - [ ] `grid grid-cols-2 gap-[15px]`; each card `border:2px solid #1c1712`, class `card-shadow`, mono name, 14px desc, tan mono `★ {stars} / {lang}` (★ in rust)
  Done when:
    - [ ] four project cards render in a 2×2 grid with the offset shadow
    - [ ] stars/language show in tan monospace with a rust star

- [ ] C-7 — Now section
  Goal: SectionHeading `06 — NOW` + a bulleted list of current activities and a
  tan mono `// last updated …` line.
  Why: the "/now page" convention; simple content but keep the serif list and
  the monospace timestamp comment from the reference.
  Files:
    - components/sections/Now.jsx
  Steps:
    - [ ] `<SectionHeading number="06" label="NOW" title="What I'm doing lately" id="now"/>`
    - [ ] a `<ul>` (4 items) with the bolded keywords from the reference
    - [ ] a tan mono line `// last updated July 4, 2026`
  Done when:
    - [ ] four "now" bullets render at 17px/1.75
    - [ ] the last‑updated comment shows in tan monospace

- [ ] C-8 — Contact section + footer
  Goal: SectionHeading `07 — CONTACT` + the email paragraph (rust bold mailto),
  a mono social note, and the footer line.
  Why: closes the page with the primary CTA (email) and the playful
  "Made with Notepad." footer from the reference.
  Files:
    - components/sections/Contact.jsx
  Steps:
    - [ ] `<SectionHeading number="07" label="CONTACT" title="Say hello" id="contact"/>`
    - [ ] paragraph with a rust bold `mailto:markus@example.com` link
    - [ ] a `#5c5344` mono note about GitHub/YouTube/Twitter/LinkedIn
    - [ ] a top‑hairline footer in tan mono: `© 2026 Markus Kohler / no cookies, no trackers, just vibes. / Made with Notepad.`
  Done when:
    - [ ] the email is a rust, bold, clickable mailto link
    - [ ] the footer line renders in tan monospace above the page bottom

---

## Phase P — Interactivity & polish

- [ ] P-1 — Visitor counter (client component)
  Goal: a `"use client"` component that reads/increments a visit count in
  `localStorage` and renders it as zero‑padded amber digit tiles; place it at
  the bottom of the Sidebar.
  Why: this is the one piece of real interactivity (the reference's
  odometer‑style hit counter). It must be a client component because it touches
  `localStorage` in `useEffect`, and it should render a stable placeholder
  first to avoid hydration mismatch.
  Files:
    - components/VisitorCounter.jsx — `"use client"`, localStorage counter
  Steps:
    - [ ] `"use client"`; `useState(null)` for visits, `useEffect` to read key `mk_geosite_visits` (default 133742), increment, and save
    - [ ] render `String(v).padStart(6,'0').split('')` into amber digit tiles (bg `#0d0a07`, mono bold), under a tan mono `Visitor no.` label
    - [ ] import and render `<VisitorCounter/>` at the bottom of `Sidebar.jsx`
  Done when:
    - [ ] the sidebar shows six amber digit tiles
    - [ ] the count goes up by one on reload and persists

- [ ] P-2 — Assemble the full page
  Goal: update `app/page.js` to render every section in order inside `<main>`:
  About, Videos, Talks, Blog, Projects, Now, Contact (replacing the L‑4 smoke
  test).
  Why: this is the payoff — the whole homepage in one route, matching the
  reference top to bottom.
  Files:
    - app/page.js — Banner + Sidebar + all seven sections
  Steps:
    - [ ] import the seven section components
    - [ ] render them in order inside `<main>`, spaced like the reference (~44px between sections)
    - [ ] remove the temporary SectionHeading from L‑4
  Done when:
    - [ ] the homepage matches `design-reference.html` section‑for‑section
    - [ ] every sidebar nav link scrolls to the right section

- [ ] P-3 — Verify build & responsive pass
  Goal: production‑build the site and sanity‑check the responsive behavior
  against the reference.
  Why: `next build` catches unused imports, client/server boundary mistakes,
  and other errors the dev server tolerates — the real "does it hold together"
  check before you'd deploy.
  Files:
    - app/page.js — the thing you're verifying renders
  Commands:
    - `npm run build`
    - `npm run dev`
  Steps:
    - [ ] `npm run build` and fix any errors it reports → `npm run build`
    - [ ] resize the window: columns stack, grids drop to one column, nothing overflows
    - [ ] compare side‑by‑side with `design-reference.html`
  Done when:
    - [ ] `npm run build` completes with no errors
    - [ ] the layout holds from mobile width up to wide desktop
