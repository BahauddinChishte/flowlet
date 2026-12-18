import { getCollection, type CollectionEntry } from 'astro:content';

export type Post = CollectionEntry<'blog'>;

export const topicNames: Record<Post['data']['topic'], string> = {
  blocking: 'Blocking distractions',
  timers: 'Timers and Pomodoro',
  focus: 'Focus',
  stoicism: 'Stoicism for builders',
  learning: 'Learning with AI',
};

export async function publishedPosts(): Promise<Post[]> {
  const posts = await getCollection('blog', ({ data }) => import.meta.env.DEV || !data.draft);
  return posts.sort((a, b) => +b.data.date - +a.data.date);
}

export function readingMinutes(body: string | undefined): number {
  return Math.max(1, Math.round((body ?? '').split(/\s+/).length / 230));
}

export const formatDate = (d: Date) => d.toLocaleDateString('en-US', { year: 'numeric', month: 'long', day: 'numeric', timeZone: 'UTC' });
