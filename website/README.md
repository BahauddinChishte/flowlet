# Flowlet website

Astro site for Flowlet: home page, full features page, and social posters.

```sh
nvm use            # Node 24
npm install
npm run dev        # http://localhost:4321
npm run build      # static site in dist/
```

**Before going live:** set `REPO` in `src/config.ts` to your GitHub `user/repo`. Every download and source link reads from it.

**Deploy:** Netlify builds and publishes this folder on every push to `main` (see `netlify.toml` at the repo root). The live site is https://flow-let.netlify.app. With a custom domain, set `SITE_URL` to it in Netlify's environment variables.

**Posters:** `src/components/Poster.astro` holds a six-slide 1080×1350 carousel and the 1200×630 link preview. To re-export the PNGs into `posters/` (and refresh `public/og.png`):

```sh
npm run build && npm run preview   # in one terminal
npm run posters                    # in another
```

All feature copy lives in `src/data/features.ts`. Keep it true to the app.
