---
title: "How to block websites on a Mac (four ways, and when each one works)"
description: "Screen Time, the hosts file, a browser extension, or a focus app. What each one blocks, how easy it is to undo, and which to pick."
date: 2026-12-17
topic: blocking
---

There are four practical ways to block a website on a Mac. They differ in two things that matter more than anything else: **which browsers they cover**, and **how easy they are to undo at the exact moment you want to undo them**.

That second point is the one most guides skip. Almost any blocker works when you feel focused. The real test is the moment your code breaks, you feel stuck, and your hand moves to a new tab on its own.

## 1. Screen Time (built into macOS)

Screen Time can limit websites without installing anything.

1. Open **System Settings** and choose **Screen Time**.
2. Open **Content & Privacy** and turn it on.
3. Under **Store, Web, Siri & Game Center Content**, set **Access to Web Content** to **Limit Adult Websites**, then add the sites you want under **Restricted**.

You can also add a website under **App Limits**, which allows a site for a set amount of time each day instead of blocking it outright.

**Good for:** a permanent ban on a site you never want to see.
**Weak spots:** it applies all day, not just while you're working, and if you know the Screen Time passcode, removing a site takes a few seconds. Web limits are also most dependable in Safari.

## 2. The hosts file

Every Mac has a file at `/etc/hosts` that can point a domain at nowhere. Any browser, any app, gets nothing back.

```sh
sudo nano /etc/hosts
```

Add lines like these at the end, then save with Control-O and exit with Control-X:

```
0.0.0.0 instagram.com
0.0.0.0 www.instagram.com
0.0.0.0 facebook.com
0.0.0.0 www.facebook.com
```

Then clear the DNS cache so the change applies right away:

```sh
sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder
```

**Good for:** blocking a site everywhere on the machine, including inside apps.
**Weak spots:** it's on or off, with no notion of work hours. Undoing it is one `sudo` command, and once you've done it once, you'll do it again. Some browsers also bypass the hosts file when secure DNS is turned on.

## 3. A browser extension

Extensions like LeechBlock (Firefox and Chrome) let you block sites on a schedule or after a time limit.

**Good for:** detailed rules, such as "Reddit only after 6 p.m."
**Weak spots:** an extension only covers the browser it's installed in. Open Safari instead of Chrome and the block is gone. And turning an extension off is two clicks.

## 4. A focus app that blocks during sessions

The last approach ties blocking to a focus session. Sites are blocked while you're working and open again on your break. That matches how most people actually want this to work: nobody needs Instagram blocked at 10 p.m. on a Saturday.

[Flowlet](../../) works this way, and adds three things aimed at the moment you'd normally give in:

- **Sessions start themselves.** Open Claude, ChatGPT or Gemini, as an app or a website, and a focus session begins. There's no Start button to forget.
- **Pausing isn't an exit.** A paused session still blocks. Only a finished session, a break, or one of a few daily allowed passes opens the feeds again.
- **Quitting takes 15 seconds.** Quit or end a session early and you have to wait, then confirm. Force quit it and it reopens with the session intact.

It covers Safari, Chrome, Brave, Edge, Arc and Vivaldi by watching the front tab and sending blocked sites to a page with the time left on your session. It doesn't cover Firefox, which doesn't let other apps see its tabs.

## Which one should you use?

| Method | Covers | Only during work? | How easy to undo |
| --- | --- | --- | --- |
| Screen Time | Mostly Safari | No | A passcode |
| Hosts file | Every browser and app | No | One terminal command |
| Browser extension | One browser | Can be scheduled | Two clicks |
| Focus app with sessions | Several browsers | Yes | Built to be slow |

If you want a site gone for good, use the hosts file or Screen Time. If what you want is to stop drifting while you work, and still have your evenings, use something that blocks during focus sessions and makes leaving one deliberate.

The best blocker isn't the strictest one. It's the one that's still on at 9:06, when you hit the error.
