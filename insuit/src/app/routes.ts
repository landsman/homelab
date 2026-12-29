export const ROUTES = {
  home: '/',
  hire: '/work-with-me',
  contact: '/contact',
  cv: '/cv',
  // The blog: the list here, each post at /blog/<slug>, a Czech one at
  // /cs/blog/<slug>.
  blog: '/blog',
  // No route: the path the "nothing here" page is prerendered from, into the
  // 404.html Pages answers every unknown address with (src/server.ts).
  notFound: '/404',
} as const

/** Every page of the site: a new entry in ROUTES is tested without being listed again. */
export const PAGES = Object.values(ROUTES).filter(path => path !== ROUTES.notFound)

/** The list of posts, by the language of the page around it. */
export const BLOG_ROUTES = { en: ROUTES.blog, cs: '/cs/blog' } as const

/** A post's address, by the language it is written in. */
export const POST_ROUTES = { en: '/blog/$slug', cs: '/cs/blog/$slug' } as const
export const postPath = ({ lang, slug }: { lang: keyof typeof POST_ROUTES; slug: string }) =>
  POST_ROUTES[lang].replace('$slug', slug)

/**
 * The language of the interface at an address: what is under /cs/ is Czech. By
 * the address alone, so the build and the browser agree on a page that does
 * not exist too: Pages answers one there with NOT_FOUND_PAGES' Czech one.
 */
export const localeAt = (pathname: string) => (pathname.startsWith('/cs/') ? 'cs' : 'en')

/** The "nothing here" page in each language, each with no route behind it. */
export const NOT_FOUND_PAGES: string[] = [ROUTES.notFound, `/cs${ROUTES.notFound}`]
