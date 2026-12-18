# Launch kit

Links used below:
- **Site:** https://bahauddinchishte.github.io/flowlet/
- **Repo and download:** https://github.com/BahauddinChishte/flowlet

Before posting anywhere, publish a GitHub release with `Flowlet.zip` attached, so "Download" actually downloads something.

Posters are in `website/posters/`:
- `flowlet-launch.png` (1080×1350): the feed post
- `flowlet-launch-story.png` (1080×1920): Instagram and LinkedIn stories
- `flowlet-slide-1.png` … `flowlet-slide-6.png`: the carousel
- `flowlet-link-preview.png`: shown automatically when the site link is shared

Post in this order over one or two days: X and LinkedIn first (your own audience), then Reddit, then Show HN, then Product Hunt once a few people have tried it and you have real feedback to quote.

---

## X / Twitter (thread)

**1/** (attach `flowlet-launch.png`)
I'd open Claude to learn something.
Twenty minutes later I'd be on Instagram.

So I built a focus timer for Mac that starts itself.

It's called Flowlet. Free and open source. 🧵

**2/** (attach `flowlet-slide-3.png`)
The trick: it starts a focus session the moment you open Claude, ChatGPT or Gemini, as an app or in the browser.

No Start button to forget.

**3/** (attach `flowlet-slide-4.png`)
While the session runs, Instagram and Facebook are blocked in Safari, Chrome, Arc, Brave, Edge and Vivaldi.

Pausing doesn't unblock them. You get a Seneca quote and the time left instead.

**4/** (attach `flowlet-slide-5.png`)
Quitting takes 15 seconds. Long enough for the urge to pass.

Force quit it and it comes straight back with your session intact.

**5/**
No account. Nothing leaves your Mac. About 1% CPU.
MIT licensed, so you can read every line.

Download it here: github.com/BahauddinChishte/flowlet

---

## LinkedIn (attach the carousel as a PDF, or `flowlet-launch.png`)

I kept losing mornings the same way.

I'd open Claude to learn something. Hit an error I didn't understand. "Quick look" at Instagram. Forty minutes gone, error still waiting in the other tab.

It wasn't a willpower problem. It was a timing problem. The moment I most needed discipline was the exact moment I felt worst about the work.

So I built Flowlet, a focus timer for Mac that makes those decisions earlier:

→ It starts a focus session the moment you open Claude, ChatGPT or Gemini.
→ It blocks Instagram, Facebook and anything you add until the session ends. Pausing doesn't unblock them.
→ Quitting takes 15 seconds, enough time for the urge to pass.

It's free, open source, needs no account, and nothing leaves your Mac.

If you learn or build with AI tools and keep drifting into feeds, try it and tell me what's missing: github.com/BahauddinChishte/flowlet

---

## Reddit: r/macapps

Read the subreddit rules first. Self-promotion is usually allowed if you say you're the developer and the app is free. Pick the "Free" or "Open source" flair if there is one.

**Title:** I made a free, open-source focus timer that starts itself when you open Claude/ChatGPT and blocks Instagram until the session ends

**Body:**
Hi r/macapps, I'm the developer. I built this for myself and I'm sharing it in case it helps anyone else.

**The problem:** I'd open an AI chat to learn something, get stuck, and end up in a feed. Every focus app I tried waited for me to press Start (I forgot) and let me press Quit (I did).

**What Flowlet does:**
- Starts a focus session when Claude, ChatGPT, Codex or Gemini comes to the front (app or website). Optional; you can add your own triggers.
- Blocks sites (Instagram and Facebook by default) in Safari, Chrome, Arc, Brave, Edge and Vivaldi during focus. Pausing doesn't unblock.
- Strict mode: quitting, skipping or resetting mid-session needs a 15-second wait. It also reopens itself if force-quit.
- A floating timer (capsule, ring, pill or minimal), or a notch timer on MacBooks with a notch.
- Local stats and streaks, generated ambient sounds, global shortcuts.

**Honest limitations:** it's not notarized yet, so macOS asks you to click "Open Anyway" once. Firefox isn't supported for blocking (it can't be scripted). It's a commitment device, not a lock; a determined person can get around it.

No account, no analytics, about 1% CPU. MIT licensed.

GitHub: https://github.com/BahauddinChishte/flowlet

I'd love feedback, especially on what made you quit other focus apps.

---

## Hacker News: Show HN

**Title:** Show HN: Flowlet – a Mac focus timer that starts when you open your AI tools

**URL:** https://github.com/BahauddinChishte/flowlet

**First comment (post it yourself right after submitting):**
Hi HN. I built Flowlet after noticing that I almost never got distracted while things were going well. It happened a few seconds after hitting an error, which is exactly when I was worst at making decisions.

So instead of asking for more discipline, Flowlet moves the decisions earlier:

- Sessions start on their own when Claude, ChatGPT or Gemini comes to the front (NSWorkspace activation for apps, plus a front-tab check over AppleScript for supported browsers).
- Sites are blocked by watching the front tab every 2 s, and only while a browser is frontmost, then redirecting to a local page. Pausing doesn't unblock.
- In strict mode, a launchd agent with a PathState KeepAlive on a lock file reopens the app if it's killed mid-session, and the session is restored from its absolute end time.

It's Swift/SwiftUI with a small tested core, about 1% CPU while running, no network calls at all. Not notarized yet (that's the $99), so first launch needs "Open Anyway".

Happy to talk about the design, and about what doesn't work well yet.

---

## Product Hunt

**Name:** Flowlet
**Tagline (60 chars max):** The Mac focus timer that starts itself and blocks feeds
**Topics:** Productivity, Mac, Open Source

**Description:**
Flowlet starts a focus session the moment you open Claude, ChatGPT or Gemini, blocks Instagram, Facebook and anything else you choose until it ends, and makes quitting take 15 seconds. Floating or notch timer, local stats, generated ambient sound. Free, open source, no account.

**Maker comment:**
Hey Product Hunt 👋 I built Flowlet because I kept opening Claude to learn and ending up on Instagram. The fix wasn't more willpower; it was moving the decisions to a better moment. Flowlet starts itself, keeps the feeds closed while you work, and makes leaving a session a deliberate choice instead of a reflex. It's free and open source. I'd love to hear what would make it fit your day.

**Gallery order:** `flowlet-launch.png`, slides 3, 4 and 5, then a screen recording of the hero demo on the site.

---

## Instagram

**Feed post:** the six-slide carousel (`flowlet-slide-1.png` to `flowlet-slide-6.png`).

**Caption:**
You opened Claude to learn. You ended up on Instagram. 😅

Flowlet is a free Mac app that:
1. Starts a focus session when you open your AI tools
2. Blocks the feeds until the session ends
3. Makes quitting take 15 seconds

Open source, no account. Link in bio.

#productivity #macapps #focus #studywithme #learntocode #stoicism #deepwork

**Story:** `flowlet-launch-story.png`, with a link sticker to the site.

---

## Short versions (for replies and DMs)

- Flowlet: a free Mac focus timer that starts itself when you open Claude or ChatGPT, and blocks Instagram until the session ends. github.com/BahauddinChishte/flowlet
- If you keep drifting into feeds while learning with AI, this is what I built for that: github.com/BahauddinChishte/flowlet
