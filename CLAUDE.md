# Lanedeck creatives

Videos and images for Lanedeck, made and judged by agents. Start with `/creative-run`.

- `product/` holds the facts, limits, formats, checks and look. `captures/` holds real screens of the app with sample data. `runs/` is work in progress. `delivered/` is what passed.
- The Captures workflow draws the screens on a GitHub runner, from the ref named in `capture-ref`. The app never runs on a person's Mac for this.
- A person changes `product/`, `scripts/` or `.claude/`, in a session started with `LANEDECK_MAINTAIN=1 claude`. Any change there makes the calibration invalid.
- Nothing is published from here. No prices, competitors or launch plans in this branch: the repository is public.
- Tests: `python3 -m unittest discover tests`.
