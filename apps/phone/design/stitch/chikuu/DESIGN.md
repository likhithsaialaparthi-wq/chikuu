---
name: Chikuu
colors:
  surface: '#faf8ff'
  surface-dim: '#cdd9fe'
  surface-bright: '#faf8ff'
  surface-container-lowest: '#ffffff'
  surface-container-low: '#f2f3ff'
  surface-container: '#e9edff'
  surface-container-high: '#e1e8ff'
  surface-container-highest: '#d9e2ff'
  on-surface: '#0d1b36'
  on-surface-variant: '#564336'
  inverse-surface: '#23304d'
  inverse-on-surface: '#edf0ff'
  outline: '#8a7263'
  outline-variant: '#ddc1b0'
  surface-tint: '#944a00'
  primary: '#944a00'
  on-primary: '#ffffff'
  primary-container: '#ff8a1f'
  on-primary-container: '#633000'
  inverse-primary: '#ffb783'
  secondary: '#006a62'
  on-secondary: '#ffffff'
  secondary-container: '#81f3e5'
  on-secondary-container: '#006f66'
  tertiary: '#68548d'
  on-tertiary: '#ffffff'
  tertiary-container: '#b49edc'
  on-tertiary-container: '#463369'
  error: '#ba1a1a'
  on-error: '#ffffff'
  error-container: '#ffdad6'
  on-error-container: '#93000a'
  primary-fixed: '#ffdcc5'
  primary-fixed-dim: '#ffb783'
  on-primary-fixed: '#301400'
  on-primary-fixed-variant: '#713700'
  secondary-fixed: '#84f5e8'
  secondary-fixed-dim: '#66d9cc'
  on-secondary-fixed: '#00201d'
  on-secondary-fixed-variant: '#005049'
  tertiary-fixed: '#ebdcff'
  tertiary-fixed-dim: '#d3bcfc'
  on-tertiary-fixed: '#230f45'
  on-tertiary-fixed-variant: '#503d73'
  background: '#faf8ff'
  on-background: '#0d1b36'
  surface-variant: '#d9e2ff'
typography:
  display-hero:
    fontFamily: Quicksand
    fontSize: 48px
    fontWeight: '700'
    lineHeight: 60px
    letterSpacing: -0.02em
  display-hero-mobile:
    fontFamily: Quicksand
    fontSize: 36px
    fontWeight: '700'
    lineHeight: 44px
    letterSpacing: -0.01em
  headline-lg:
    fontFamily: Quicksand
    fontSize: 32px
    fontWeight: '700'
    lineHeight: 40px
  headline-lg-mobile:
    fontFamily: Quicksand
    fontSize: 26px
    fontWeight: '700'
    lineHeight: 34px
  headline-md:
    fontFamily: Quicksand
    fontSize: 24px
    fontWeight: '600'
    lineHeight: 32px
  headline-sm:
    fontFamily: Quicksand
    fontSize: 20px
    fontWeight: '600'
    lineHeight: 28px
  body-lg:
    fontFamily: Nunito Sans
    fontSize: 18px
    fontWeight: '500'
    lineHeight: 28px
  body-md:
    fontFamily: Nunito Sans
    fontSize: 16px
    fontWeight: '400'
    lineHeight: 24px
  body-sm:
    fontFamily: Nunito Sans
    fontSize: 14px
    fontWeight: '400'
    lineHeight: 20px
  label-lg:
    fontFamily: Quicksand
    fontSize: 16px
    fontWeight: '700'
    lineHeight: 22px
    letterSpacing: 0.01em
  label-md:
    fontFamily: Quicksand
    fontSize: 14px
    fontWeight: '600'
    lineHeight: 18px
  label-sm:
    fontFamily: Quicksand
    fontSize: 12px
    fontWeight: '600'
    lineHeight: 16px
    letterSpacing: 0.02em
rounded:
  sm: 0.5rem
  DEFAULT: 1rem
  md: 1.5rem
  lg: 2rem
  xl: 3rem
  full: 9999px
spacing:
  gutter: 1.5rem
  gutter-mobile: 1rem
  margin: 2rem
  margin-mobile: 1.25rem
  space-xs: 0.375rem
  space-sm: 0.75rem
  space-md: 1.25rem
  space-lg: 2rem
  space-xl: 3rem
---

## Brand & Style

This design system powers an interactive, voice-first multilingual companion for early childhood learners (ages 3–8) across Indian language contexts (Telugu, Kannada, Hindi, and English), while offering an analytical, reassuring portal for parents. 

The aesthetic is a duality of **Tactile Organic Warmth** for parents and **Immersive Luminescent Wonder** for children:
- **Child Space (Adventure & Dialogue):** Evokes magical evening bedtime stories, wonder, curiosity, and comfort. Elements feel responsive, glowing, pillow-soft, and encouraging. Failures are framed as exploratory nudges rather than red-alert errors.
- **Parent Space (Insights & Curriculum):** Grounded, tranquil, literate, and trustworthy. Evokes calm stewardship, celebrating cultural roots, speech fluency progress, and holistic language development without hyper-competitive pressure.

The overarching design style fuses **Warm Tactile Minimalism** (analog paper textures, generous whitespace, pillowy squircle geometry) with **Luminescent Tactility** (soft ambient back-glows on audio inputs, volumetric pressable elements, and physical bubble-like buttons designed for developing motor skills).

## Colors

The system uses a contextual dual-palette architecture keyed to the active operational mode:

### Parent Portal (Default Surface Palette)
- **Primary (`#FF8A1F`):** Radiant Mango Orange. Sparks optimism, action, and playful vitality. Hover state transitions to `#E6760D`.
- **Secondary (`#26A69A`):** Peafowl Teal. Brings balance, educational depth, and focused clarity to reports and navigation. Accent highlight shifts to `#4DB6AC`.
- **Tertiary (`#B39DDB` / `#CE93D8`):** Surya's Companion Lavender. Soft emotional bridge representing warmth, curiosity, and story prompts.
- **Neutral Core (`#14213D` / `#1C2833`):** Deep Twilight Navy. Delivers high-contrast legibility for body reading without the harsh starkness of pure black.
- **Backgrounds & Surfaces:** Canvas sits on `#F5F3EE` (Warm Organic Cream). Elevated cards use `#FFFFFF` with whisper-soft borders on `#E8E4DA`.

### Child Explorer Mode (Immersive Overrides)
When Voice/Child Explorer initiates, the background environment transforms dynamically:
- **Canvas Gradient:** 3-stop twilight sky flowing diagonally from Deep Midnight `#111D4A` through Jewel Deep Teal `#0C4B59` into Lagoon Emerald `#0B6B6D`.
- **Voice Focus / Primary Action (`#FF7A00`):** Electric Clementine. Emits an ambient radial glow (`rgba(255, 122, 0, 0.45)`) that pulses in sync with speech detection thresholds.
- **Reward Gold (`#FFD166`):** Starlight Amber. Reserved for celestial badges, stars, pronunciation streaks, and level progression confetti.
- **Text & Foreground:** Shifting to high-contrast Soft Chalk `#FFFDF9` with muted lavender-gray captions (`#D1C4E9`).

## Typography

The typography strategy prioritizes phonetic clarity, open counterforms, and rounded terminals that mirror early reading letterforms taught in preschool and primary pedagogy.

### Font System & Multilingual Script Stacks
- **Headlines & Display:** `Quicksand` provides rounded geometric anchors that eliminate intimidation and evoke approachable warmth.
- **Body & Continuous Copy:** `Nunito Sans` provides open letterforms, clear ascenders/descenders, and balanced x-heights suited for bilingual subtitles and parental telemetry.
- **Indic Script Fallbacks:**
  - **Telugu (తెలుగు):** Fallback sequence `Noto Sans Telugu`, `Tenali Ramakrishna`, sans-serif. Line heights must expand by 15-20% systematically for Telugu to accommodate vowel markers (maatrās) above and below consonant glyphs without clipping.
  - **Kannada (ಕನ್ನಡ):** Fallback sequence `Noto Sans Kannada`, `Hubballi`, sans-serif.
  - **Hindi / Devanagari (हिन्दी):** Fallback sequence `Noto Sans Devanagari`, `Baloo 2`, sans-serif. The continuous shirorekha (top hanging line) requires proportional vertical tracking.

### Child Accessibility Rules
- Body text sizes intended for child viewports must never drop below 18px (`body-lg`).
- Word-level highlighting during real-time speech synthesis uses rounded pill bounding highlights with high-contrast text shifts.

## Layout & Spacing

The layout model balances strict parental productivity with expansive, unconstrained child exploratory play.

### Grid Systems
- **Parent Portal (Desktop & Tablet):** 12-column fluid grid, maximum content container width `1200px`, `1.5rem` gutters, and `2rem` outer margins. Modules reflow logically into 2-column or 3-column comparative widgets for language acquisition tracking.
- **Parent Portal (Mobile):** 4-column fluid layout with `1rem` gutters and `1.25rem` screen edge margins.
- **Child Voice Experience (Cross-Device):** Centered circular and orbital staging area. Eliminates structural column lines in favor of an ergonomic action hub anchored in the lower thumb/finger safe-zone.

### Child-Specific Ergonomic Geometry
- Minimum interactive target sizing across Child Mode is strictly `64px` for auxiliary buttons and `96px` to `112px` for primary recording/listening triggers.
- Tap zones enforce a minimum deadband gap of `1.5rem` (`space-lg`) between clickable objects to prevent accidental edge taps by developing motor skills.

## Elevation & Depth

Visual hierarchy uses pillowy physical planes rather than stark technological drop shadows. 

### Elevation Tiers (Parent Light Mode)
- **Level 0 (Base Canvas):** `#F5F3EE` flat matte background.
- **Level 1 (Card & Content Blocks):** `#FFFFFF` surface with a crisp structural hairline border (`1px solid #E8E4DA`) and a diffused warm shadow: `0 4px 16px -2px rgba(28, 40, 51, 0.04)`.
- **Level 2 (Interactive Floating Modules / Menus):** `0 12px 32px -4px rgba(28, 40, 51, 0.08)`, border softened to `rgba(232, 228, 218, 0.6)`.
- **Level 3 (Modal Sheets & Parent Gate Overlays):** `0 24px 48px -8px rgba(20, 33, 61, 0.16)`.

### Tactile Depth & Luminescence (Child Dark Mode)
- **Tactile Button Chamfers:** Child-facing primary buttons utilize dual-layer pseudo-skeuomorphic box shadows: a solid 4px push-down edge (`#C95E00` beneath `#FF7A00`) that translates down `4px` when pressed, simulating a real physical rubber toy button.
- **Aura / Microphone Glow:** The central voice activation button uses an animated 3-tier ambient luminescence:
  - Base: `0 8px 24px rgba(255, 122, 0, 0.35)`
  - Active Listening: Multi-ring expansion pulsing between `0 0 0 12px rgba(255, 122, 0, 0.2)` and `0 0 0 28px rgba(255, 122, 0, 0)`.
- **Ethereal Elements:** Constellations and learning step pins float above the midnight canvas with soft cyan and gold halation (`box-shadow: 0 0 14px rgba(255, 209, 102, 0.45)`).

## Shapes

The design system adopts a **Pill-shaped (Level 3)** geometry. Sharp corners are strictly prohibited across all viewports to preserve a gentle, friendly, and child-safe physical metaphor.

- **Micro Controls & Chips:** Fully pill-radiused (`9999px`).
- **Standard Cards & Modals:** Generous squircles using `24px` (`rounded-lg`) on mobile devices and `32px` to `36px` (`rounded-xl`) on tablet/desktop displays.
- **Child Voice Button:** Pure concentric circle (`50%` radius), housed within squircle-padded touch containers.
- **Progression Containers:** Tubular rounded tracks (`rounded-full`) that cradle jewel-toned pill indicators.

## Components

### Buttons
- **Child Giant Mic Button:** Minimum size `96px × 96px` (desktop: `112px × 112px`). Round circular base colored `#FF7A00` with an animated soundwave SVG icon in pure white. Includes a distinct physical bottom bevel (`4px solid #D96200`). On active state, button shifts vertically downward by 4px, flattening the shadow.
- **Parent Action Buttons:** Pill-shaped (`rounded-full`), height `48px`, padding `0 24px`. Primary uses `#FF8A1F` background with `#FFFFFF` text. Secondary uses `#26A69A` with high contrast text. Hover triggers a subtle elevation raise and background saturation shift to `#E6760D`.

### Voice Audio Bubbles & Dialogue Cards
- Asymmetrical cloud/squircle speech bubbles (`28px` corner radii with a smoothed `6px` radius tail).
- Multilingual prompt text displays dual-script headers: the primary Indic script on line one (`headline-sm`, e.g., Telugu "నమస్కారం!"), paired immediately beneath with Romanized phonetic assistance or regional translation (`body-sm`).
- Built-in slow-tempo audio replay trigger (`44px` minimum tap icon button) aligned to the right margin of every bubble.

### Chips & Language Selectors
- Height `40px` for adult settings, `56px` for child language switchers.
- Base style: `#FFFFFF` surface with `1.5px solid #E8E4DA`. Active selection shifts to `#26A69A` fill with `#FFFFFF` bold lettering, or Lavender `#B39DDB` when selecting auxiliary dialect modes.

### Progress Steppers & Star Trackers
- **Star Counters:** Soft pill capsule with `#111D4A` tinted glass fill or `#FFFFFF` pill containing an animated `#FFD166` star vector and numerical streak tally in `Quicksand Bold`.
- **Milestone Path (Curriculum):** Non-linear connected floating islands with bubbly nodes (`56px` diameter) linked by dotted, bouncy path lines. Completed nodes burst with soft golden star particles.

### Form Inputs & Parental Passcode Gate
- **Input Fields:** Warm cream interior (`#FAF9F6`), `20px` border-radius, `52px` height, bordered in `#E8E4DA`. Focused state introduces a smooth `#26A69A` outline with `0 0 0 3px rgba(38, 166, 154, 0.2)`.
- **Parent Gate Challenge Modal:** Mathematical or written text challenge (e.g., "Triple of four in Hindi numerals") preventing toddler escape into subscription settings, housed within a friendly `32px` squircle modal.

### Cards
- Zero harsh boundaries. Outlines use muted natural beige (`#E8E4DA`). Padding is generous (`24px` to `32px`). Content separates via whitespace (`space-md`) rather than visual divider rules.