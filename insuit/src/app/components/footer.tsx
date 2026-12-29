import { Link, useMatches, useRouterState } from '@tanstack/react-router'
import { BLOG_ROUTES, ROUTES } from '@/app/routes'
import { ThemeToggle } from '@/app/components/theme-toggle'
import { m } from '@/paraglide/messages.js'

export function Footer() {
  const pathname = useRouterState({ select: s => s.location.pathname })
  // Back is one level up, which the page's own route names (`staticData.up`,
  // as a post names the blog's list); home for every page that does not.
  const up = useMatches({ select: matches => matches.at(-1)?.staticData.up }) ?? ROUTES.home
  // On a list of posts, the way to the list in the other language.
  const onList = Object.values(BLOG_ROUTES).some(path => path === pathname)
  const other = onList
    ? (['en', 'cs'] as const).find(lang => BLOG_ROUTES[lang] !== pathname)
    : undefined
  const toOther = other && m.blog_translation({}, { locale: other })

  return (
    <footer>
      <nav className="links" aria-label={m.common_nav_label()}>
        {pathname === ROUTES.home ? (
          <>
            <Link to={ROUTES.hire}>{m.hire_heading()}</Link>
            <Link to={ROUTES.cv}>{m.common_nav_cv()}</Link>
            <Link to={ROUTES.blog}>{m.common_nav_blog()}</Link>
            <Link to={ROUTES.contact}>{m.contact_heading()}</Link>
          </>
        ) : (
          // The arrow is for the eye; a screen reader is told "Back", not
          // "leftwards arrow, Back". Exact: the page Back leads to is not the
          // page it is on, though /blog is the start of a post's address.
          <Link to={up} aria-label={m.common_nav_back()} activeOptions={{ exact: true }}>
            {`← ${m.common_nav_back()}`}
          </Link>
        )}
      </nav>

      {other && (
        // Named in the language it leads to, as a post's link to its translation.
        <Link
          to={BLOG_ROUTES[other]}
          // Keeps `?qa=true`, so the other list shows its hidden posts too.
          search={true}
          className="blog-translation"
          lang={other}
          hrefLang={other}
          aria-label={toOther}
          data-tooltip={toOther}
        >
          <span className="icon-language" aria-hidden="true" />
        </Link>
      )}
      {/* Beside a lone Back there is room; the home page's menu has none, and
          there it sits top right (routes/__root.tsx). */}
      {pathname !== ROUTES.home && <ThemeToggle />}
    </footer>
  )
}
