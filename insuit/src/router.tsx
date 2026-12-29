import { createRouter } from '@tanstack/react-router'
import { type BLOG_ROUTES, localeAt, type ROUTES } from '@/app/routes'
import { NotFoundPage } from '@/features/not-found/not-found-page'
import { overwriteGetLocale } from '@/paraglide/runtime.js'
import { routeTree } from '@/routeTree.gen'

// In the browser the address says the language; src/server.ts does the same for
// the build.
if (!import.meta.env.SSR) overwriteGetLocale(() => localeAt(window.location.pathname))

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
