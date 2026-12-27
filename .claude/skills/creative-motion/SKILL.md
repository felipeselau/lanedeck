---
name: creative-motion
description: How to build a Lanedeck film in HyperFrames so that it passes the gate - real captures, states, pointer, timing. Preloaded into motion-maker.
user-invocable: false
---

# Building the film

The gate checks files, not intentions. These rules are what it reads.

## Files

- `index.html` starts from the staged template. Keep `#root` and its `data-` attributes.
- Every image comes from `assets/`, unchanged. Crop with CSS, never by making a new file.
- Text sits in the HTML, one approved line of copy in one element, letter for letter. No text from JavaScript or from CSS `content`. The only other texts allowed are `name` and `address` from `product/facts.json`.
- Nothing loads from the network except the pinned GSAP script in the template.

## HyperFrames

- Each scene is `<div class="clip" data-start="4" data-duration="6">` directly inside `#root`.
- One paused GSAP timeline in `window.__timelines["main"]`. Position every tween by absolute seconds, and use `fromTo`, so that any second can be drawn on its own.
- No `Date.now()`, `Math.random()`, timers or CSS transitions.
- `npx hyperframes docs gsap` and `npx hyperframes docs data-attributes` have the details.

## The panel

A capture is the whole panel in one state, twice its real size or more, with square corners and no shadow. Give its wrapper the corner radius and the one shadow from the style. Show a capture at up to its pixel size: above that it looks soft.

Put all states of one scene in one wrapper, on top of each other, aligned at the top left, at the same scale. The wrapper is a direct child of `#root`. Move and scale only the wrapper, with transforms. States can differ in height: animate the wrapper's clip with `clip-path`, never its size.

To change state, fade the next state in over 0.25 s while the one below stays, so that the unchanged parts do not blink. Do not slide, morph or recolour a part of the panel, and do not cover a part of it to hide a value.

To make a row readable, scale the wrapper up and crop with the frame's edge or with `clip-path`. Never cut a row or a word in half at rest.

## The pointer

An action is a plain arrow pointer: an inline SVG path, ink fill with a 3 px white outline, about 56 px tall. It moves to the control in 0.5 to 0.8 s with ease out, stops, and presses by scaling to 88 percent for 0.12 s. The next state appears right after the press, never before. Find the control in the capture and put the tip of the arrow on it, in pixels of the capture times the wrapper's scale. Keep the pointer inside the wrapper, so that both move together. Hide it when nothing is pressed.

## Before the gate

Look at the snapshots as a stranger would: is the panel the first thing seen, can the copy be read in a 390 px wide picture, and is anything cropped, overlapping or left over from the scene before?
