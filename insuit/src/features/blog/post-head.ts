import { canonical, pageMeta } from '@/app/page-meta'
import { SITE_URL } from '@/app/site'
import { BLOG_ROUTES, postPath } from '@/app/routes'
import { alternates, POST_LANGS, type PostLang, type PostMeta } from '@/features/blog/post.types'
import { translationOf } from '@/features/blog/posts'
import { m } from '@/paraglide/messages.js'
import styles from '@/styles/components/blog.css?url'

/** A post's <head>, for the route of either language. */
export function postHead(post?: PostMeta) {
  // No post, no data: the root's "page not found" tags stay.
  if (!post) return {}
  const path = postPath(post)
  const other = translationOf(post)
  return {
    meta: pageMeta({
      // Its language is named, not asked for: a link to it may be loading this
      // ahead, from a page in the other one.
      title: m.blog_post_title({ title: post.title }, { locale: post.lang }),
      description: post.description,
      path,
      type: 'article',
      locale: POST_LANGS[post.lang],
      localeAlternate: other && POST_LANGS[other.lang],
      image: post.image,
      published: post.published,
      updated: post.updated,
      hidden: post.hidden,
    }),
    links: [
      ...(post.hidden ? [] : [canonical(path)]),
      // Both languages, this one included, as search engines ask, and English
      // for a reader of neither.
      ...(other ? alternates(post, other) : []).map(({ hreflang, post }) => ({
        rel: 'alternate',
        hrefLang: hreflang,
        href: SITE_URL + postPath(post),
      })),
      { rel: 'stylesheet', href: styles },
    ],
  }
}

/**
 * The list's <head>, in either language. The two lists are one page in two
 * languages, so each names both, and English for a reader of neither.
 */
export function listHead(lang: PostLang) {
  const other = lang === 'en' ? 'cs' : 'en'
  return {
    meta: pageMeta({
      // Named, not asked for, as a post's title is.
      title: m.blog_title({}, { locale: lang }),
      description: m.blog_description({}, { locale: lang }),
      path: BLOG_ROUTES[lang],
      locale: POST_LANGS[lang],
      localeAlternate: POST_LANGS[other],
    }),
    links: [
      canonical(BLOG_ROUTES[lang]),
      ...alternates({ lang }, { lang: other }).map(({ hreflang, post }) => ({
        rel: 'alternate',
        hrefLang: hreflang,
        href: SITE_URL + BLOG_ROUTES[post.lang],
      })),
      // The blog's styles load on its pages only, not with the site's (index.css).
      { rel: 'stylesheet', href: styles },
    ],
  }
}
