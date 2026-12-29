import { ICONS } from '@/app/assets'
import { SITE_URL } from '@/app/site'
import { m } from '@/paraglide/messages.js'

type Page = {
  title: string
  description: string
  /** The page's own path, for the address a shared link shows. */
  path: string
  type?: 'website' | 'profile' | 'article'
  /** Kept out of search results. */
  hidden?: boolean
  /** The page's Open Graph locale, when it is not the site's. */
  locale?: string
  /** The Open Graph locale of the same page in another language, when there is one. */
  localeAlternate?: string
  /** The link preview's picture, 1200×630, when it is not the site's card. */
  image?: { src: string; alt: string }
  /** For an article: when it came out and last changed, YYYY-MM-DD. */
  published?: string
  updated?: string
}

/**
 * A page's <title> and the tags a search engine or a link preview reads, for a
 * route's `head`. A route's tags replace the root's of the same name — and the
 * root's say "page not found" (routes/__root.tsx), so every page needs these.
 */
export function pageMeta({
  title,
  description,
  path,
  type = 'website',
  hidden,
  locale,
  localeAlternate,
  image = { src: ICONS.share, alt: m.common_share_image_alt() },
  published,
  updated,
}: Page) {
  return [
    { title },
    { name: 'description', content: description },
    { name: 'robots', content: hidden ? 'noindex, nofollow' : 'index, follow' },

    { property: 'og:type', content: type },
    { property: 'og:url', content: SITE_URL + path },
    { property: 'og:title', content: title },
    { property: 'og:description', content: description },
    { property: 'og:image', content: SITE_URL + image.src },
    // The card's size, og/og.html's canvas — keep the two in sync.
    { property: 'og:image:width', content: '1200' },
    { property: 'og:image:height', content: '630' },
    { property: 'og:image:alt', content: image.alt },
    ...(locale ? [{ property: 'og:locale', content: locale }] : []),
    ...(localeAlternate ? [{ property: 'og:locale:alternate', content: localeAlternate }] : []),
    ...(published ? [{ property: 'article:published_time', content: published }] : []),
    ...(updated ? [{ property: 'article:modified_time', content: updated }] : []),

    { name: 'twitter:card', content: 'summary_large_image' },
    { name: 'twitter:title', content: title },
    { name: 'twitter:description', content: description },
    { name: 'twitter:image', content: SITE_URL + image.src },
  ]
}

/**
 * The page's one true address, for its route's `links`: a copy of it (`?utm_…`,
 * a post reprinted on Medium) counts for this page in search. Not for a page
 * kept out of search.
 */
export const canonical = (path: string) => ({ rel: 'canonical', href: SITE_URL + path })
