/** The languages a post can be written in, and each one's Open Graph locale. */
export const POST_LANGS = { en: 'en_US', cs: 'cs_CZ' } as const
export type PostLang = keyof typeof POST_LANGS

/** A post's front matter, from vite/blog.ts; the slug is its file's name. */
export type PostMeta = {
  slug: string
  title: string
  description: string
  lang: PostLang
  /** YYYY-MM-DD, the day it came out. */
  published: string
  /** YYYY-MM-DD, the last time its content changed, when it has. */
  updated?: string
  /** Its own link-preview picture, in place of the site's card: 1200×630,
      under public/, and what it shows. */
  image?: { src: string; alt: string }
  /** Left out of the list (but for /blog?qa=true) and the sitemap, and out of
      search results: found by its address only. */
  hidden?: true
  /** The same post in the other language, by its name; it names this one back. */
  translation?: string
}

/**
 * The addresses of one post in its languages, for hreflang: each by its
 * language, and the English one again as x-default, for a reader of neither.
 */
export const alternates = <P extends Pick<PostMeta, 'lang' | 'slug'>>(...posts: P[]) => [
  ...posts.map(post => ({ hreflang: post.lang as string, post })),
  ...posts.filter(post => post.lang === 'en').map(post => ({ hreflang: 'x-default', post })),
]
