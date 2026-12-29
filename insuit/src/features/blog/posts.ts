import { use } from 'react'
import { notFound } from '@tanstack/react-router'
import type { MDXContent, MDXModule } from 'mdx/types'
import type { PostLang, PostMeta } from '@/features/blog/post.types'
import { getLocale } from '@/paraglide/runtime.js'

// One MDX file per post in content/blog/<year>/, its name the slug. Its front
// matter comes from vite/blog.ts (bundled with the list, newest first); its
// body is the component @mdx-js/rollup compiles it to, a chunk fetched when the
// post is opened.
const metas = import.meta.glob<PostMeta>('/content/blog/*/*.mdx', {
  query: '?meta',
  import: 'default',
  eager: true,
})
/** Every post, newest first. A hidden one's title and address are in the
    bundle like the rest: hidden is out of the list, not secret. */
export const POSTS = Object.values(metas).sort((a, b) => b.published.localeCompare(a.published))

/**
 * The same post in the other language, when a reader of this one may be
 * offered it: a hidden translation only from a hidden post, so a link does not
 * give it away before it is out.
 */
export const translationOf = (post: PostMeta, posts = POSTS) => {
  const other = posts.find(({ slug }) => slug === post.translation)
  return other && (!other.hidden || post.hidden) ? other : undefined
}

const bodies = import.meta.glob<MDXModule>('/content/blog/*/*.mdx')
// The build has made sure no two posts share a name (vite/blog.ts).
const paths = new Map(Object.entries(metas).map(([file, post]) => [post.slug, file]))
const path = (slug: string) => paths.get(slug)!

// One fetch per post, shared by the loader and the page.
const fetches = new Map<string, Promise<MDXModule>>()
const fetchBody = (slug: string) => {
  if (!fetches.has(slug)) fetches.set(slug, bodies[path(slug)]())
  return fetches.get(slug)!
}
const loaded = new Map<string, MDXContent>()

/** A post by its address, which its language is a part of. */
export async function loadPost(slug: string, lang: PostLang) {
  const meta = POSTS.find(post => post.slug === slug && post.lang === lang)
  if (!meta) throw notFound()
  loaded.set(slug, (await fetchBody(slug)).default)
  return meta
}

/**
 * The post's body. The loader has it at build time and before a link opens a
 * post, so the HTML file holds the whole text. Only the page the browser loads
 * first is taken over without the loader running; there the body's chunk is
 * fetched while the prerendered text stays on screen (the <Suspense> in
 * post-page.tsx).
 */
export const usePostBody = (slug: string) => loaded.get(slug) ?? use(fetchBody(slug)).default

// UTC, so the build and the browser print the same day.
export const formatDate = (date: string) =>
  new Intl.DateTimeFormat(getLocale(), { dateStyle: 'long', timeZone: 'UTC' }).format(
    new Date(date)
  )
