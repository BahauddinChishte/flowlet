import { defineConfig } from 'astro/config';
import sitemap from '@astrojs/sitemap';

// SITE_URL / BASE_PATH are set by the GitHub Pages workflow (served under /<repo>). On Netlify, URL is set automatically.
export default defineConfig({
  site: process.env.SITE_URL || process.env.URL || 'https://example.com',
  base: process.env.BASE_PATH || '/',
  integrations: [sitemap({ filter: (page) => !page.includes('/posters/') })],
});
