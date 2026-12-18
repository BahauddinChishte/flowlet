import { defineConfig } from 'astro/config';
import sitemap from '@astrojs/sitemap';

// SITE_URL / BASE_PATH are set by the deploy workflow (e.g. GitHub Pages serves under /<repo>).
export default defineConfig({
  site: process.env.SITE_URL || 'https://example.com',
  base: process.env.BASE_PATH || '/',
  integrations: [sitemap({ filter: (page) => !page.includes('/posters/') })],
});
