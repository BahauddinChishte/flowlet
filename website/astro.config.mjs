import { defineConfig } from 'astro/config';
import sitemap from '@astrojs/sitemap';

// SITE_URL / BASE_PATH are set by the deploy workflow (e.g. GitHub Pages serves under /<repo>).
// On Netlify, URL is set automatically to the site's primary address.
export default defineConfig({
  site: process.env.SITE_URL || process.env.URL || 'https://example.com',
  base: process.env.BASE_PATH || '/',
  integrations: [sitemap({ filter: (page) => !page.includes('/posters/') })],
});
