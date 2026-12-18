import { defineCollection } from 'astro:content';
import { glob } from 'astro/loaders';
import { z } from 'astro/zod';

const blog = defineCollection({
  loader: glob({ pattern: '**/*.md', base: './src/content/blog' }),
  schema: z.object({
    title: z.string(),
    description: z.string().max(170),
    date: z.coerce.date(),
    updated: z.coerce.date().optional(),
    /** Topic cluster, for grouping and related posts. */
    topic: z.enum(['blocking', 'timers', 'focus', 'stoicism', 'learning']),
    draft: z.boolean().default(false),
  }),
});

export const collections = { blog };
