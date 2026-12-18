# Flowlet website

Astro site for Flowlet: home page, full features page, and social posters.

```sh
nvm use            # Node 24
npm install
npm run dev        # http://localhost:4321
npm run build      # static site in dist/
```

**Before going live:** set `REPO` in `src/config.ts` to your GitHub `user/repo`. Every download and source link reads from it.

**Deploy:** pushing to `main` runs `.github/workflows/site.yml`, which publishes to GitHub Pages. Turn it on once under the repo's Settings > Pages > Source: GitHub Actions. With a custom domain, set `SITE_URL` to it and `BASE_PATH` to `/` in that workflow.

**Posters:** `src/components/Poster.astro` holds a six-slide 1080×1350 carousel and the 1200×630 link preview. To re-export the PNGs into `posters/` (and refresh `public/og.png`):

```sh
npm run build && npm run preview   # in one terminal
npm run posters                    # in another
```

All feature copy lives in `src/data/features.ts`. Keep it true to the app.
