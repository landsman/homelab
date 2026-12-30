import { createRouter } from '@tanstack/react-router'
import { type BLOG_ROUTES, localeAt, type ROUTES } from '@/app/routes'
import { NotFoundPage } from '@/features/not-found/not-found-page'
import { overwriteGetLocale } from '@/paraglide/runtime.js'
import { routeTree } from '@/routeTree.gen'

// In the browser the address says the language; src/server.ts does the same for
// the build.
if (!import.meta.env.SSR) overwriteGetLocale(() => localeAt(window.location.pathname))

// A tab open across a deploy asks for a page's code by its old name, which the
// new build no longer has. Reload it once, into the new build; a second failure
// within ten seconds is a real one, and is left to show.
if (!import.meta.env.SSR)
  window.addEventListener('vite:preloadError', event => {
    const last = Number(sessionStorage.getItem('reloaded-for-chunk'))
    if (Date.now() - last < 10_000) return
    sessionStorage.setItem('reloaded-for-chunk', String(Date.now()))
    event.preventDefault()
    window.location.reload()
  })

export const getRouter = () =>
  createRouter({
    routeTree,
    defaultNotFoundComponent: NotFoundPage,
    scrollRestoration: true,
    // A page's code is fetched when a link to it is hovered or touched, so the
    // click that follows does not wait for it.
    defaultPreload: 'intent',
  })

declare module '@tanstack/react-router' {
  interface Register {
    router: ReturnType<typeof getRouter>
  }
  // What a route can say about itself to the layout around it.
  interface StaticDataRouteOption {
    /** Where the footer's Back leads from this page: one level up. Home when a
        route does not say (app/components/footer.tsx). */
    up?:
      | Exclude<(typeof ROUTES)[keyof typeof ROUTES], typeof ROUTES.notFound>
      | (typeof BLOG_ROUTES)[keyof typeof BLOG_ROUTES]
  }
}
