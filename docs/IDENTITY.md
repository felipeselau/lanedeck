# Lanedeck identity

Three readings of the same starting point, the lane: one lane for each branch, worktree or agent. Everything is drawn in Core Graphics in `Sources/WorkApp/Artwork`. The comparison is `docs/identity/proposals.png`.

- Draw everything again: `swift build && .build/debug/WorkApp --identity docs/identity`.
- Write the iconset of the current choice: `.build/debug/WorkApp --icon DIR`.
- Change the choice: `AppIcon.current`.

There are no letters. The menu bar icon is a template image with two states that differ by shape, drawn separately for 18 and 16 pt. "Needs you" covers a branch with a problem and an agent waiting for an answer. An agent that is only working keeps the icon calm.

## A. Ahead (recommended)

One whole divided into lanes. The one that needs you moves ahead of the others.

- Menu bar: a whole disc when calm; its middle lane slides out when something needs you.
- Accent `#3D7BE8`, tile `#10275A`, light `#EEF3FB`, dark `#0B1326`.
- Limits: it is the most abstract of the three and does not show a finished lane. The diagonal edges are slightly softer than vertical ones on a 1x screen.

## B. Bend

Lanes of a running track on the same bend. Yours is solid and stops where you stopped.

- Menu bar: three even lanes when calm; the middle one thickens and stops short when something needs you.
- Accent `#D0453C`, tile `#9C2230`, light `#F8F2F0`, dark `#1F1214`.
- Limits: three arcs can remind people of a feed or a wireless signal, mostly in the menu bar. Red can also look like an error in an app that lists failures.

## C. Approach

Lanes seen in depth. The one that calls you comes close; the others stay in the distance.

- Menu bar: three even lanes when calm; the middle one comes forward and the others move back when something needs you.
- Accent `#F79A1E`, tile `#24272D`, light `#F3F2EF`, dark `#17181B`.
- Limits: it can be read as a road, so as a map or driving app. The dark tile almost disappears on a dark background. At 32 px and below it shows three lanes instead of five.

## Why A

It has the simplest silhouette, survives 16 px and one colour, and its two menu bar states are the idea itself: the disc is whole, or it is not. The dark blue tile and white glass make it a relative of Trackdeck. The composition is different: one shape cut on the diagonal, with no slider, buttons or canvas.
