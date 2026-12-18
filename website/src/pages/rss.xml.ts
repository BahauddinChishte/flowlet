import rss from '@astrojs/rss';
import { getCollection } from 'astro:content';
import type { APIContext } from 'astro';

export async function GET(context: APIContext) {
  const base = import.meta.env.BASE_URL.replace(/\/?$/, '/');
  const posts = (await getCollection('blog', ({ data }) => !data.draft)).sort((a, b) => +b.data.date - +a.data.date);
  return rss({
    title: 'Flowlet blog',
    description: 'Focus, blocking distractions on a Mac, and doing the work.',
    site: new URL(base, context.site),
    items: posts.map((p) => ({ title: p.data.title, description: p.data.description, pubDate: p.data.date, link: `${base}blog/${p.id}/` })),
  });
}
