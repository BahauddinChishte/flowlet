# Contributing to Flowlet

Thanks for wanting to help. Flowlet is a small, focused Mac app, and contributions of every size are welcome: a typo fix, a bug report, a new blog post, or a feature.

## Before you start

- **Bugs:** open an issue with steps to reproduce, your macOS version and what you expected.
- **Features:** open an issue first and describe the problem it solves. Flowlet stays small on purpose, so it's worth agreeing on the idea before you write the code.
- **Small fixes** (typos, docs, obvious bugs) can go straight to a pull request.

## Building the app

You need macOS 13 or later and the Xcode command line tools (`xcode-select --install`). Full Xcode isn't required.

```sh
swift build            # compile
swift test             # run the tests in Tests/FlowletCoreTests
./scripts/build-app.sh # build Flowlet.app into build/
./scripts/install.sh   # build, install to /Applications and launch
```

Logic that can be tested without the UI (the timer, stats, quotes, auto-start rules, domain matching) lives in `Sources/FlowletCore` and should come with tests. App code lives in `Sources/Flowlet`.

## Working on the website

The site is in `website/` (Astro, Node 24). See `website/README.md`. Blog posts are Markdown files in `website/src/content/blog/`; the topics still open are listed in `website/content-plan.md`.

## Pull requests

- Keep each pull request to one change, and explain the *why* in the description.
- Run `swift build` and `swift test` before opening it.
- Match the surrounding code style. Comments explain why, not what.
- Flowlet never sends data anywhere. Changes that add network calls, analytics or accounts won't be merged.
- Keep it light: the timer should stay around 1% CPU while running. If you touch anything that redraws, check Activity Monitor.

## Code of conduct

Be kind and assume good intent. See [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).
