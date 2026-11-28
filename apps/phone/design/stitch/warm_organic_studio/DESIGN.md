---
name: Warm Organic Studio
colors:
  surface: '#fff8f5'
  surface-dim: '#f0d5c0'
  surface-bright: '#fff8f5'
  surface-container-lowest: '#ffffff'
  surface-container-low: '#fff1e8'
  surface-container: '#ffeadb'
  surface-container-high: '#ffe3ce'
  surface-container-highest: '#f9ddc8'
  on-surface: '#27190c'
  on-surface-variant: '#544336'
  inverse-surface: '#3d2d1f'
  inverse-on-surface: '#ffeee2'
  outline: '#877364'
  outline-variant: '#dac2b1'
  surface-tint: '#904d00'
  primary: '#904d00'
  on-primary: '#ffffff'
  primary-container: '#e8892b'
  on-primary-container: '#562c00'
  inverse-primary: '#ffb77c'
  secondary: '#1e6c2a'
  on-secondary: '#ffffff'
  secondary-container: '#a5f6a2'
  on-secondary-container: '#26732f'
  tertiary: '#006687'
  on-tertiary: '#ffffff'
  tertiary-container: '#00ade2'
  on-tertiary-container: '#003c51'
  error: '#ba1a1a'
  on-error: '#ffffff'
  error-container: '#ffdad6'
  on-error-container: '#93000a'
  primary-fixed: '#ffdcc2'
  primary-fixed-dim: '#ffb77c'
  on-primary-fixed: '#2e1500'
  on-primary-fixed-variant: '#6d3900'
  secondary-fixed: '#a5f6a2'
  secondary-fixed-dim: '#8ad988'
  on-secondary-fixed: '#002105'
  on-secondary-fixed-variant: '#005316'
  tertiary-fixed: '#c1e8ff'
  tertiary-fixed-dim: '#72d2ff'
  on-tertiary-fixed: '#001e2b'
  on-tertiary-fixed-variant: '#004d66'
  background: '#fff8f5'
  on-background: '#27190c'
  surface-variant: '#f9ddc8'
typography:
  display:
    fontFamily: Quicksand
    fontSize: 32px
    fontWeight: '700'
    lineHeight: 40px
    letterSpacing: -0.01em
  headline-lg:
    fontFamily: Quicksand
    fontSize: 24px
    fontWeight: '700'
    lineHeight: 32px
    letterSpacing: -0.005em
  headline-md:
    fontFamily: Quicksand
    fontSize: 20px
    fontWeight: '600'
    lineHeight: 28px
  title-md:
    fontFamily: Nunito Sans
    fontSize: 18px
    fontWeight: '700'
    lineHeight: 26px
  body-lg:
    fontFamily: Nunito Sans
    fontSize: 18px
    fontWeight: '500'
    lineHeight: 28px
  body-md:
    fontFamily: Nunito Sans
    fontSize: 16px
    fontWeight: '500'
    lineHeight: 24px
  label-lg:
    fontFamily: Nunito Sans
    fontSize: 16px
    fontWeight: '700'
    lineHeight: 22px
  label-md:
    fontFamily: Nunito Sans
    fontSize: 14px
    fontWeight: '600'
    lineHeight: 20px
  indic-child-reader:
    fontFamily: Nunito Sans
    fontSize: 22px
    fontWeight: '600'
    lineHeight: 36px
rounded:
  sm: 0.25rem
  DEFAULT: 0.5rem
  md: 0.75rem
  lg: 1rem
  xl: 1.5rem
  full: 9999px
spacing:
  gutter: 1.5rem
  gutter-mobile: 1rem
  margin: 2rem
  margin-mobile: 1rem
  space-xs: 0.5rem
  space-sm: 0.75rem
  space-md: 1rem
  space-lg: 1.5rem
  space-xl: 2rem
---

## Brand & Style

This design system crafts an inviting, tactile learning sanctuary tailored for early childhood exploration (ages 3–8) and their discerning parents. The experience rejects hyper-stimulating, gamified neon tropes in favor of an organic, picture-book sensibility rooted in warmth, safety, and focused curiosity.

The visual direction marries warm minimalism with tactile craft:
- **Tone:** Grounded, affectionate, literary, and deeply encouraging without being chaotic.
- **Physicality:** Creamy textured backgrounds, crisp white activity tiles, gentle outlines, and soft rounded physical forms evoke hand-bound journals, wooden puzzles, and high-end Montessori learning materials.
- **Audience Resonance:** Children encounter generous touch targets, clear optical contours, and friendly rounded letterforms. Parents and educators encounter an unhurried, clean editorial structure free of intrusive gradient noise or patronizing gamification.

## Colors

The palette draws directly from natural elements—clay, sunlight, foliage, and unbleached fiber. Contrast is strictly tuned for developing visual perception and ease of reading.

- **Canvas & Surface Base:** Warm Organic Cream (`#FFF8EE`) acts as the foundational canvas, reducing eye fatigue compared to sterile pure white.
- **Card & Component Plinths:** Crisp Pure White (`#FFFFFF`) isolates focal learning games, cards, and input fields from the background.
- **Primary Brand Action:** Surya Orange (`#E8892B`) commands focal interactive items, primary confirmations, and learning progression gates.
- **Secondary / Success Accent:** Soft Leaf Green (`#4E9A51`) provides positive reinforcement, achievements, and restorative secondary highlights.
- **Ink & Typography:** Deep Warm Charcoal-Ink (`#3A2A1C`) grounds all primary content. It preserves organic warmth while maintaining crisp AA/AAA contrast without the harshness of pure `#000000`.
- **Secondary Muted Text:** Warm Earth Brown (`#7A6956`) designates metadata, auxiliary labels, and passive instructions.
- **Structural Outlines:** Subtle Warm Biscuit (`#EFE4D3`) structures borders, segmented bars, and dividers.

## Typography

The typographic hierarchy prioritizes phonemic recognition, legibility for emerging readers, and rhythmic comfort.

- **Display & Headings (Quicksand):** Selected for its organic open counters, circular geometry, and soft humanist terminals. It feels approachable and joyful without appearing disorderly.
- **Body & Functional UI (Nunito Sans):** Balances clarity with a gentle, rounded construction that aids word-shape retention for young eyes.
- **Multilingual & Indic Scripts (Telugu, Kannada, Hindi):** Child literacy demands augmented vertical clearance. Indic scripts must render at a minimum of 20px–24px size with an expanded line-height ratio of 1.6×–1.8× to ensure that matras, complex conjuncts (samyuktaksharas), and ottulu never touch or degrade.
- **Formatting Restraints:** Avoid uppercase letter-spacing on children's copy. Uppercase lockouts are forbidden; all titles follow standard sentence or title case.

## Layout & Spacing

The layout model is governed by an 8-point spatial rhythm with intentional negative space to prevent sensory overload.

- **Layout Structure:** 12-column responsive fluid grid on desktop (max content bound: 1140px), 8-column layout on tablet, and 4-column layout on mobile devices.
- **Touch Ergonomics:** Young motor skills require elevated target volumes. All interactive controls, cards, and activity triggers possess a minimum touch boundary of 56px × 56px, padded with generous margins (`space-md` to `space-lg`).
- **Rhythm & Grouping:**
  - `space-xs` (8px): Micro-spacing between paired badges, icon-label relationships.
  - `space-sm` (12px): Internal button padding, compact item lists.
  - `space-md` (16px): Standard gap between interactive list rows, form groupings.
  - `space-lg` (24px): Padding within cards, modular container gutters.
  - `space-xl` (32px): Structural spacing between learning units and activity clusters.

## Elevation & Depth

This system avoids synthetic glowing drop shadows, harsh skeuomorphic bevels, and glassmorphic blurs. Depth is conveyed strictly through tonal stacking and a single, disciplined ambient shadow:

- **Ambient Grounding:** A single shadow definition anchors elevated layers: `0 4px 16px rgba(58, 42, 28, 0.05)`. This warm-ink shadow grounds cards naturally on the `#FFF8EE` surface as if cut from matte Bristol board.
- **Layering Principle:**
  - *Layer 0 (Canvas):* Warm Organic Cream (`#FFF8EE`).
  - *Layer 1 (Plinths & Boards):* Crisp Pure White (`#FFFFFF`) with a 1.5px subtle outline (`#EFE4D3`) and the standard ambient shadow.
  - *Layer 2 (Floating Overlays / Modals):* Pure White with `0 8px 24px rgba(58, 42, 28, 0.08)`, framed by `#EFE4D3`.
- **Physical Restraint:** No directional hard light sources, no inner neon highlights, and no saturated parent-facing gradients.

## Shapes

The shape system employs continuous, friendly curves between 20px and 24px (`rounded-lg` to `rounded-xl`) to establish safe, smooth contours reminiscent of wooden toys.

- **Unified Curvature:** Buttons, cards, and dialogue prompts use a 20px–24px radius (`rounded-lg` / `rounded-xl`).
- **Anti-Conflict Rule:** Pill caps (full radius) are prohibited for primary containers and standard buttons to avoid conflicting with the card silhouettes. The entire interface maintains visual cohesion through harmonized squircle-like roundness.
- **Badges & Small Elements:** Scale proportionally to a 10px–12px radius, preserving the geometric relationship with larger containers.

## Components

### Buttons & Interactive Controls
- **Primary Action Button:** Solid Surya Orange (`#E8892B`) fill with Crisp White text (`#FFFFFF`) set in `label-lg`. Height is fixed at 56px, corner radius at 20px. Resting state includes no heavy shadows; active state depresses subtly by 2px with an inner warm tone (`#D47A22`).
- **Secondary Button:** Surface of Crisp Pure White (`#FFFFFF`), border of 1.5px solid `#EFE4D3`, and Deep Charcoal-Ink (`#3A2A1C`) text.
- **Success Action:** Soft Leaf Green (`#4E9A51`) reserved for module completions and milestone transitions.

### Cards & Content Tiles
- Built on `#FFFFFF` backgrounds with 20px–24px corner radii, bounded by a 1.5px border of `#EFE4D3`, and resting upon the signature warm shadow `0 4px 16px rgba(58, 42, 28, 0.05)`.
- Internal padding is locked to `space-lg` (24px).
- Tile covers use soft, illustrative scenes framed within identical corner-radius containers.

### Inputs & Selectors
- Form fields feature an unbleached fill of `#FFFFFF`, 1.5px border in `#EFE4D3`, and 16px vertical padding.
- Focused state transitions the border to Surya Orange (`#E8892B`) with a 2px stroke without introducing blur rings.
- Checkboxes and radios are enlarged to a 28px × 28px hit-box with rounded corners (8px radius for checkboxes, circular for radios) with a 2px active stroke in Leaf Green or Surya Orange.

### Chips & Filter Tags
- Height: 40px with a 14px corner radius.
- Inactive: `#FFFFFF` surface with `#EFE4D3` border and `#7A6956` text.
- Active: Warm biscuit fill (`#F5ECE0`), bordered by `#E8892B`, with `#3A2A1C` bold label.

### Iconography Guidelines
- Emojis are strictly disallowed as core UI icons.
- Icons must follow a unified 2px monoline stroke, rounded stroke-caps, and rounded joins, rendering in either `#3A2A1C` or `#E8892B`.

### Child-Directed Progress Indicators
- Linear and radial meters utilize a thick 12px pill track tinted in `#EFE4D3`, filled by Soft Leaf Green (`#4E9A51`) with rounded ends, providing visual milestones that are clear and celebration-oriented.