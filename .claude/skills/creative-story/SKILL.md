---
name: creative-story
description: Rules and file format for the story of a Lanedeck film or still, before anything is animated. Preloaded into creative-director.
user-invocable: false
---

# Writing the story

Read `product/facts.json`, `product/formats.json`, `product/style.md` and `captures/manifest.json` first.

## What works

- The first scene shows the problem on a real screen: what finished work left on the Mac. No logo, title card or question before it.
- The story follows one developer's moment: see what agents left, see what still needs you, clean what is done, restore one thing.
- One scene teaches one thing: an action on the panel, then its effect on the panel.
- The film makes sense without sound. The words name what the picture shows and add nothing it does not.
- Copy is a short plain sentence, eight words or fewer, except the approved tagline. The viewer needs 0.8 s plus 0.4 s for each word.
- When the format asks for the tagline, use both lines of `tagline` in `facts.json`, letter for letter. They may sit in different scenes.
- Say "clean" ("limpar" in Portuguese), never "close" ("fechar"): people did not understand it.
- Stay inside `limits` in `facts.json`.
- The last scene shows the name Lanedeck, large, with the address under it. In a README film it takes 4 s or less.
- Hand and Mac are never drawn. An action is a plain arrow pointer on the real control.

## File

```json
{
  "language": "en",
  "angle": "the idea in one sentence",
  "scenes": [
    {
      "id": "trail",
      "start": 0,
      "end": 4,
      "learn": "what the viewer now understands",
      "copy": ["Your agents leave a trail."],
      "claims": ["trail"],
      "captures": ["screens/trail-light-en.png"],
      "motion": "what moves, in what order, and why"
    }
  ]
}
```

- Scenes follow each other without a gap, from 0.
- `claims` are keys of `claims` in `facts.json`. A claim with evidence needs a matching capture in the same scene. The format lists the claims that must appear.
- `captures` are keys of `files` in the manifest, named `<state>-<light or dark>-<en or pt-BR>.png`. Each is the whole panel in one state. List every state that the scene shows, in order. For an action, list the state before it and the state after it. Use one language and one appearance in the whole film.
- `copy` is the only text allowed on screen besides the name and text inside captures. Do not use numbers, exclamation marks, comparisons or praise.
- For a still, use one scene from 0 to 1.
