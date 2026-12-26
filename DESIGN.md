---
# Generated from Design/tokens.json by scripts/gen-tokens.py. Do not edit
# this block: change the tokens there and run `make tokens`.
version: alpha
name: "Paneler"
colors:
  # The format's name for the accent. In code it is always `accent`.
  primary: "{colors.light.accent}"
  light:
    canvas: "#f5f7fa" # The window background. Pages, sheets and the capture panel sit on it.
    sidebar: "#eceff4" # The navigation column: one step darker than canvas, so the page sits forward.
    panel: "#ffffff" # Section cards: the surface rows live on.
    raised: "#ffffff" # Toasts, menus and anything that floats; always with border-subtle and shadow-raised.
    hover: "#eef3f8" # Fill of a row, nav item or plain button under the pointer.
    selected: "#e2eef8" # Fill of the open page in the navigation column. Pair with text.
    display: "#eef2f7" # A display drawn to scale in FrameMap and LayoutMap: the ground places sit on.
    border-subtle: "#e4e9f0" # Hairlines between rows and around cards. Divides; never the only sign of a control.
    border: "#cfd8e3" # Outlines of text fields, selects and secondary buttons, beside a fill that marks them.
    border-strong: "#7a859c" # Edges that must read on their own at 3:1: key caps, a display's outline, the dashed outline of a missing place.
    text: "#141c2e" # Titles, position and display names: what the eye lands on.
    text-secondary: "#434e66" # Body copy and descriptions under a page title or in a card.
    text-tertiary: "#5c6781" # Meta: display sizes, counts, captions, commands to copy.
    text-placeholder: "#8b95ab" # Placeholders and disabled labels only. Below 4.5:1; never for content.
    accent: "#0477bf" # Paneler's sky, from the icon's title bar. The one primary button in a view, the switch tint, a place's edge in FrameMap.
    accent-hover: "#03629e" # Primary button under the pointer or pressed.
    on-accent: "#ffffff" # Text and glyphs on accent and accent-hover.
    accent-text: "#0369a1" # Links, text buttons and the step a list is on.
    accent-tint: "#e3f2fc" # A place's fill in FrameMap and LayoutMap; info banners, with accent-text on it.
    success: "#16754a" # Allowed, added, working: text and glyphs, always beside a word.
    success-tint: "#e4f5ec" # Background of a success badge, with success on it.
    warning: "#8f5b00" # Worth fixing, Paneler still works: text and glyphs, always beside a word.
    warning-tint: "#fbf1dc" # Background of a warning badge or banner, with warning or text on it.
    danger: "#be3128" # Failed, refused, or a button that removes: text and glyphs, always beside a word.
    danger-tint: "#fce8e6" # Background of an error banner or danger badge; a destructive button under the pointer.
    focus-ring: "#0477bf" # Keyboard focus outline on every focusable control.
    tile-sky: "#0369a1" # Navigation tile behind a white symbol: Positions. The same in both themes.
    tile-teal: "#0f7c8a" # Navigation tile: Layouts. The same in both themes.
    tile-violet: "#6f4fd8" # Navigation tile: Displays. The same in both themes.
    tile-rose: "#c8364b" # Navigation tile: Health. The same in both themes.
    tile-neutral: "#6b7590" # Navigation tile: General. The same in both themes.
  dark:
    canvas: "#0e131c"
    sidebar: "#0a0e16"
    panel: "#151b27"
    raised: "#1b2231"
    hover: "#212a3a"
    selected: "#1a2d42"
    display: "#1f2737"
    border-subtle: "#242e40"
    border: "#323e54"
    border-strong: "#7a86a0"
    text: "#eef2f8"
    text-secondary: "#bac3d4"
    text-tertiary: "#959fb6"
    text-placeholder: "#6c7790"
    accent: "#38bdf8"
    accent-hover: "#67cdf9"
    on-accent: "#0b1222"
    accent-text: "#7dd3fc"
    accent-tint: "#0f2d44"
    success: "#4dc28a"
    success-tint: "#15302a"
    warning: "#e5b14c"
    warning-tint: "#33291a"
    danger: "#f38176"
    danger-tint: "#3a1f21"
    focus-ring: "#67cdf9"
    tile-sky: "#0369a1"
    tile-teal: "#0f7c8a"
    tile-violet: "#6f4fd8"
    tile-rose: "#c8364b"
    tile-neutral: "#6b7590"
typography:
  title-1: # A welcome step's title. Once per window.
    fontFamily: "-apple-system, BlinkMacSystemFont, \"SF Pro Text\", system-ui, sans-serif"
    fontSize: "28px"
    fontWeight: 600
    lineHeight: "34px"
    letterSpacing: "-0.4px"
  title-2: # Page and sheet titles.
    fontFamily: "-apple-system, BlinkMacSystemFont, \"SF Pro Text\", system-ui, sans-serif"
    fontSize: "20px"
    fontWeight: 600
    lineHeight: "26px"
    letterSpacing: "-0.2px"
  headline: # Section titles above cards; a position's or layout's name.
    fontFamily: "-apple-system, BlinkMacSystemFont, \"SF Pro Text\", system-ui, sans-serif"
    fontSize: "13px"
    fontWeight: 600
    lineHeight: "18px"
  body: # Everything you read: rows, descriptions, menus. The macOS standard size.
    fontFamily: "-apple-system, BlinkMacSystemFont, \"SF Pro Text\", system-ui, sans-serif"
    fontSize: "13px"
    fontWeight: 400
    lineHeight: "19px"
  body-strong: # The value in a sentence; button titles.
    fontFamily: "-apple-system, BlinkMacSystemFont, \"SF Pro Text\", system-ui, sans-serif"
    fontSize: "13px"
    fontWeight: 500
    lineHeight: "19px"
  caption: # Meta under or beside a value. The smallest readable size.
    fontFamily: "-apple-system, BlinkMacSystemFont, \"SF Pro Text\", system-ui, sans-serif"
    fontSize: "11px"
    fontWeight: 500
    lineHeight: "14px"
    letterSpacing: "0.1px"
  code: # Coordinates, resolutions, paths and paneler commands, so columns of numbers line up.
    fontFamily: "\"SF Mono\", ui-monospace, Menlo, monospace"
    fontSize: "12px"
    fontWeight: 400
    lineHeight: "17px"
  keycap: # One key of a shortcut, in KeyCaps.
    fontFamily: "\"SF Mono\", ui-monospace, Menlo, monospace"
    fontSize: "12px"
    fontWeight: 500
    lineHeight: "16px"
rounded:
  radius-sm: "6px" # Text fields, buttons, key caps, displays in FrameMap.
  radius-md: "10px" # Rows, banners, nav items.
  radius-lg: "14px" # Section cards, toasts and sheets.
  radius-pill: "999px" # Status badges and step dots.
spacing:
  space-1: "4px" # Icon to text; between key caps.
  space-2: "8px" # Between controls in a row; a section title to its card.
  space-3: "12px" # Row padding inside a card; banner padding.
  space-4: "16px" # Card padding and the inset of a row.
  space-6: "24px" # Between sections on a page.
  space-8: "32px" # Page and sheet padding.
  size-control: "26px" # Height of every button.
  size-control-lg: "30px" # Height of the buttons that finish a sheet or step (Back, Continue, Save).
  size-field: "28px" # Height of text fields and selects.
  size-row: "30px" # Height of a navigation row.
  size-tile: "20px" # Navigation tile: a white symbol on a coloured rounded square.
  size-sidebar: "216px" # Width of the navigation column.
shadow:
  light:
    shadow-card: "0 1px 2px rgba(20,28,46,0.05), 0 6px 20px rgba(20,28,46,0.05)" # Section cards: barely there, so the page stays airy.
    shadow-raised: "0 8px 28px rgba(20,28,46,0.14)" # Toasts, menus and sheets.
  dark:
    shadow-card: "0 1px 2px rgba(0,0,0,0.35)"
    shadow-raised: "0 8px 28px rgba(0,0,0,0.5)"
---

# Paneler design

How Paneler looks, sounds and moves, and why. Read this before you add or change anything a person sees. The block above holds the exact values and is generated; everything below is written by hand.

Where things live:

- `@Design/tokens.json` is the source of every color, size, radius, shadow and text style. `make tokens` writes them to `Sources/Paneler/DesignTokens.swift` and to the block above. `make test` fails when either is out of date, or when a color pair the app relies on is too faint to read in either theme.
- `@Sources/Paneler/Design.swift` and `@Sources/Paneler/Controls.swift` draw the pages and controls. Use those before you make a new one.
- In Swift a token's name loses its dashes: `text-secondary` is `DS.Palette.textSecondary`, `space-4` is `DS.Space.space4`, `title-2` is `DS.TextStyle.title2`.

## Overview

Paneler puts windows exactly where you said, on every display, from a shortcut or a command. Its own window is where people check and change that, so it should feel like a calm, precise instrument: quiet surfaces, real numbers, and one color for the thing that matters. The layout follows **System Settings**, and the controls match betterlink, so the two apps read as one family.

The one memorable thing is the **place motif**, taken from the app icon: a display drawn at its true shape, with the window's place drawn on it to scale. Everything else stays quiet so that picture is what people look at.

It should not feel like a control room, a design tool or a dashboard of numbers.

## Colors

Light is the first theme and dark follows the system. Every color token has both values.

- **Surfaces** step forward from `sidebar` (the page list) to `canvas` (the page) to `panel` (cards) to `raised` (toasts and what floats). The steps are small on purpose: the order tells you what is on top, not the contrast.
- **Text** has three reading levels: `text` for what the eye should land on, `text-secondary` for descriptions, `text-tertiary` for meta and commands. All three pass 4.5:1 on every surface. `text-placeholder` does not, so it is only for placeholders and disabled labels.
- **Accent** is the one primary action in a view, a switch that is on, and the edge of a place. `accent-text` is for links and text buttons, and `accent-tint` fills a place or an info banner.
- **States** are `success`, `warning` and `danger`, each on its own tint and always beside a word.
- **Edges**: `border-subtle` divides rows and frames cards. `border` outlines fields and secondary buttons. Both are too faint to carry meaning alone. `border-strong` passes 3:1 and is for an edge that has to be seen by itself, such as an empty place or a checkbox.
- **Tiles** (`tile-*`) are the squares behind the page list's symbols. They are the same in both themes and hold a white symbol at 4.5:1.

## Typography

The app uses the system face, SF Pro, with SF Mono for coordinates, paths and commands. The sizes are the Mac's own.

- `title-2` is the title of a page or sheet, `headline` a section's title or a position's name, `body` everything you read, `body-strong` a value and a button's label, `caption` the meta under or beside a value.
- `title-1` is for a tour step's title, once per step. `keycap` is for the keys of a shortcut.
- Weights are 400, 500 and 600. At 13 pt, weight and color carry the hierarchy, not size.
- People choose a text size in General, from 12 to 18 pt (13 at first). It is kept on each Mac. Text styles and `size-*` tokens follow it by themselves, so the values above are the ones at the default size. Any other length that holds text goes through `DS.scaled`, and any other font size through `DS.text`. Spacing, radii, hairlines and pictures of displays stay fixed. Windows and panels grow with larger text, up to the size of the screen (`WindowSize`).

## Layout

- The window goes down to 780 × 540 pt, and further up at larger text sizes. The page list is `size-sidebar` wide, and a page's content is at most 760 pt.
- A page is a `PageHeader` (title and one line saying what the page is for), then `DSSection` cards `space-6` apart.
- A section's title sits above its card, `space-2` away. Rows have `space-4` at the sides and `space-3` above and below, with a hairline between them. The label is on the left and the control on the right.
- Spacing is a 4 pt grid: `space-1` inside a label, `space-2` between controls in a row, `space-3` inside a card, `space-6` between sections.
- A problem that stops Paneler shows as a banner at the top of every page, with the button that fixes it.

## Elevation & Depth

Flat first. A card gets `border-subtle` and `shadow-card`, which is barely visible in light and almost nothing in dark. Only what floats, such as a toast or the save panel, gets `raised` with `shadow-raised`. The primary button has a small accent shadow, and it is the only thing that glows.

## Shapes

Corners are continuous, never circular arcs. `radius-sm` is for fields and keys, `radius-md` for banners and toasts, `radius-lg` for cards and sheets, `radius-pill` for badges and switches. Buttons and page rows use `radius-sm` plus 1. An inner corner is never rounder than the one around it.

**The place motif** (`FrameMap`, `LayoutMap`):

- A display is a `display` rectangle at its true aspect ratio, with a soft `border-strong` edge (60%).
- A place is an `accent-tint` rectangle with a 1.5 pt `accent` edge, drawn to scale.
- No place yet is a dashed `border-strong` outline.

Icons are SF Symbols at text size, in the color of the words beside them. In the page list each sits white on a `size-tile` square. The app icon is drawn by `@scripts/make-icon.swift`.

## Motion

Motion confirms what the person did. It is short, eases out, and stops. The values are `DS.Motion` in `Design.swift`.

```yaml
motion:
  state-change: # hover and focus fills
    duration: 120ms
    delay: 0ms
    timingFunction: ease-out
  press: # with a scale of 0.98; no scale under Reduce Motion
    duration: 80ms
    delay: 0ms
    timingFunction: ease-out
  toast-enter: # fade, 8 pt slide; only the fade under Reduce Motion
    duration: 220ms
    delay: 0ms
    timingFunction: ease-out
  toast-exit:
    duration: 350ms
    delay: 0ms
    timingFunction: ease-out
```

Switches spring (response 0.25 s, damping 0.85). Tour steps slide 28 pt and fade in 220 ms. A window can glide to its place when the person turns that on: it is off at first, takes 200 ms unless they change it, and never goes past the place and back.

Under Reduce Motion nothing slides, scales or glides, and hover, focus and press fills change at once. Toasts and overlays still fade in and out. In a view, animate with `.motion(_:value:)`, or `DS.Motion.still` inside `withAnimation`: both read the setting, and a test fails on a plain `.animation`.

## Voice & Content Strategy

- **Tone:** plain and brief. Say what happens, in the person's words: "Put a window where you want it, then save its position." Not "Configure window placement presets."
- **Capitalization:** page titles, buttons and menu items use macOS title case ("New Position…", "Put Back Now"). Descriptions are sentences.
- **Problems** come with the button that fixes them, and on pages with the `paneler` command that does the same (`CommandHint`).
- **Numbers** are points: `x 40 · y 30 · 700 × 450`. Resolutions are `2560×1440`.
- **Words for things:** a *position* is a saved place for a window, with a shortcut. A *place* is where it puts the window on one display (paneler.json calls it a frame). *Press again* moves the window to a position's next place. A *layout* is where every app goes for a set of displays. A *drop zone* is where you drop a window you are dragging. A *display name* is like `studio`.
- Leave out exclamation marks, "simply", "just", emoji and dashes used as punctuation.
- `@AGENTS.md` has the tour's writing rules.

## Components

```yaml
components:
  button-primary: { backgroundColor: "{colors.light.accent}", textColor: "{colors.light.on-accent}", typography: "{typography.body-strong}", rounded: 7px, height: "{spacing.size-control}", padding: 0 10px }
  button-primary-hover: { backgroundColor: "{colors.light.accent-hover}", textColor: "{colors.light.on-accent}" }
  button-primary-dark: { backgroundColor: "{colors.dark.accent}", textColor: "{colors.dark.on-accent}" }
  button-primary-dark-hover: { backgroundColor: "{colors.dark.accent-hover}", textColor: "{colors.dark.on-accent}" }
  button-secondary: { backgroundColor: "{colors.light.panel}", textColor: "{colors.light.text}" }
  button-secondary-hover: { backgroundColor: "{colors.light.hover}", textColor: "{colors.light.text}" }
  button-ghost-hover: { backgroundColor: "{colors.light.accent-tint}", textColor: "{colors.light.accent-text}" }
  button-destructive-hover: { backgroundColor: "{colors.light.danger-tint}", textColor: "{colors.light.danger}" }
  field: { backgroundColor: "{colors.light.canvas}", textColor: "{colors.light.text}", typography: "{typography.body}", rounded: "{rounded.radius-sm}", height: "{spacing.size-field}" }
  nav-row-selected: { backgroundColor: "{colors.light.selected}", textColor: "{colors.light.text}", height: "{spacing.size-row}" }
  badge-success: { backgroundColor: "{colors.light.success-tint}", textColor: "{colors.light.success}", typography: "{typography.caption}", rounded: "{rounded.radius-pill}" }
  badge-warning: { backgroundColor: "{colors.light.warning-tint}", textColor: "{colors.light.warning}" }
  badge-danger: { backgroundColor: "{colors.light.danger-tint}", textColor: "{colors.light.danger}" }
```

- **Buttons**: `size-control` tall, `size-control-lg` for the large size that finishes a sheet. Secondary is the default. A disabled primary turns into a `hover` fill with `text-tertiary` words.
- **Fields and selects** (`DSTextField`, `DSSelect`, `DSPicker`): a `canvas` fill with a `border` outline. The outline darkens on hover, turns `focus-ring` at 1.5 pt with a soft halo on focus, and `danger` when the value is wrong. The menu a select opens is the system's.
- **Switch and checkbox**: 34 × 20 and 16 × 16, `accent` when on.
- **Key caps** (`KeyCaps`): each key on its own cap, at least 22 pt wide, with a firmer lower edge.
- **Command hint** (`CommandHint`): the `paneler` command for what is on screen, ready to copy. On pages only.
- **Banner** (`Banner`): an icon, the message and its fix on a state's tint.
- **Toast**: a glyph and a short message near the bottom of the display the pointer is on. Stays 1.4 s, or 3 s for an error.
- **New Position panel, drop zones and previews**: they float over the person's windows and leave the keyboard with the app underneath. Keyboard hints and Save Layout need keys, so they take the keyboard, but Paneler still doesn't become the active app.
- **Keyboard hints** (`HintsOverlay`): a small label on every control people can press in the window in front.
  - **Look:** bold SF Mono at 11 pt, `on-accent` on `accent`, with 4 pt corners and a half-point dark edge that keeps the label visible on any app's colors. It is the only bold text over 600, because it has to be read at a glance on top of someone else's window.
  - **Placement:** at the left edge of its control, centered on its height, and never past the edge of the display. Labels are short, and none is the start of another.
  - **Typing:** the letters typed so far dim to 55%, and labels that no longer match disappear. Delete takes a letter back. A letter that matches nothing beeps and changes nothing. The last letter presses the control.
  - **Closing:** Escape, a click, any shortcut or switching apps closes them. Clicks go through to the app underneath.
  - **Motion:** none. Labels appear, narrow and go at once.
- **Drop zones** (`DropOverlayView`): the places a dragged window can land, drawn at full size on the display under the pointer.
  - **Resting zone:** a 6% `accent` fill with a dashed 1.5 pt `accent` edge at 55%. Zones show only during a drag, while the reveal key is held (Shift at first) or always if the person chose that.
  - **Where the window will land:** a 20% `accent` fill with a solid 3 pt `accent` edge. A screen edge shows only this, and only while the pointer is on it. One place is lit at a time.
  - **Shape and name:** `radius-lg`, 4 pt inside the real place so neighbors don't touch. The position's name sits in the middle in `body-strong`, on a `raised` capsule with `border-subtle` and `shadow-raised`. A place too small to hold it (120 × 60) leaves the name out.
  - **Motion:** the overlay fades in over 220 ms, and the light moves between places with a 220 ms ease-out. Under Reduce Motion it moves at once.
  - **Access:** the overlay never takes a click or the keyboard, and VoiceOver skips it. Every zone is also a position with its own shortcut.

## Do's and Don'ts

Do:

- Do draw a place wherever you describe one in numbers. People check a position by its picture, and the numbers confirm it.
- Do keep one primary button in a view. The blue is how people find the next step, and two of them make them choose.
- Do say every state in a word beside its color. Some people can't tell the green from the red, and VoiceOver doesn't read color.
- Do build from the shared controls. They carry hover, focus, disabled, dark mode, text size and Reduce Motion, which a new one has to earn again.

Don't:

- Don't write a raw hex color, font size or radius in a view. A raw value has no dark version, doesn't follow the text size, and the contrast check can't see it.
- Don't use the place motif as decoration, or draw it out of scale. It is a measurement. If one is wrong, people stop trusting the rest.
- Don't fade a disabled primary button with opacity. In dark mode that left its label at about 2:1. Use the disabled style the button already has.
- Don't name a command or a flag in a toast or a floating panel. Those speak to someone in the middle of moving a window, not at a terminal.
- Don't let a toast, panel or overlay make Paneler the active app, and don't let it take the keyboard unless it needs keys. People are in the middle of something in another app, and that app has to stay in front.
- Don't let a move go past its place and bounce back. Paneler promises exact, and an overshoot looks like a miss.
- Don't use `border` or `border-subtle` as the only sign of an edge that matters. They are under 2:1. Use `border-strong`.
- Don't put words people need in `text-placeholder`. It is under 4.5:1.
- Don't use a tile color for a state or a button. The tiles only tell pages apart, and `tile-rose` next to `danger` reads as an error.
- Don't say "spot" or "cycle". The app says place and press again everywhere, and a second word for one thing makes people look for a second thing.
- Don't set text heavier than 600, except for tiny glyphs and keyboard hints. At 13 pt a bold line shouts over the title above it.
- Don't add gradients or glows. The icon, the page tiles and the primary button's shadow are the only ones, which keeps the place motif the brightest thing on a page.
- Don't put a card inside a card. The page has one level of cards, and the hairline already separates what is inside.
- Don't let a page's content set the window's width. One wide row once pushed the page list off the left edge. Split or wrap a row so it fits at the smallest window size.
- Don't use a plain `TextField`. Its text runs past the edge and the caret is lost. `DSTextField` fixes that, and a test checks that every field does.
- Don't animate for decoration, and don't skip Reduce Motion. Paneler runs all day over someone's work, and movement they didn't cause pulls their eye from it.

## Checking your work

This is a Mac app, so phone and tablet widths don't apply. A build can draw every page, sheet, tour step, toast and overlay to image files, in light and dark, with a report of anything that doesn't fit the smallest window:

```sh
make build
shots="$(mktemp -d)"
PANELER_HOME="$(mktemp -d)" PANELER_SNAPSHOT_DIR="$shots" dist/Paneler.app/Contents/MacOS/Paneler
ls "$shots"; cat "$shots/fit.txt"
```

It quits by itself after about 2 minutes. With an empty settings folder the pages are mostly empty, so for real content add positions and a layout first, the way `docs/live-test-plan.md` does for its screenshots.
Look at the pages you changed in both themes, and at the smallest and largest text size: run it again with `{"textSize": "largest"}` saved as `local.json` in the `PANELER_HOME` folder. Hover, focus and motion don't show in the images, so try those in the running app.

## Known gaps

Where the app and this file don't match yet, or nothing is decided. Don't guess past these; say which one you hit.

None right now. When you find one, write it here.
