import { useEffect, useState } from 'react'
import { Link, useRouterState } from '@tanstack/react-router'
import { POST_ROUTES } from '@/app/routes'
import type { PostLang } from '@/features/blog/post.types'
import { shownTitle } from '@/features/blog/nbsp'
import { POSTS, formatDate } from '@/features/blog/posts'
import { m } from '@/paraglide/messages.js'
import { getLocale } from '@/paraglide/runtime.js'

export function BlogPage() {
  // `?qa=true` lists the hidden posts too, marked, for checking one before it
  // is out. Read once the page runs: the file is built without a query, and
  // the first render has to match it.
  const search = useRouterState({ select: s => s.location.searchStr })
  const [qa, setQa] = useState(false)
  useEffect(() => setQa(new URLSearchParams(search).get('qa') === 'true'), [search])
  const listed = qa ? POSTS : POSTS.filter(post => !post.hidden)
  // A post and its translation are one entry, in the page's language.
  const posts = listed.filter(
    post =>
      post.lang === getLocale() ||
      !listed.some(other => other.slug === post.translation && other.lang === getLocale())
  )

  return (
    <main className="wrapper">
      <h1>{m.blog_heading()}</h1>

      {posts.length === 0 ? (
        <p className="content">{m.blog_empty()}</p>
      ) : (
        <ul className="content blog-list">
          {posts.map(post => (
            <li key={post.slug}>
              {/* One box, so the label follows the title's last word when it wraps. */}
              <span>
                <Link to={POST_ROUTES[post.lang]} params={{ slug: post.slug }} lang={post.lang}>
                  {shownTitle(post)}
                </Link>
                {post.lang !== getLocale() && (
                  <>
                    {' '}
                    <span className="blog-lang">{languageName(post.lang)}</span>
                  </>
                )}
              </span>
              <time dateTime={post.published}>{formatDate(post.published)}</time>
              {post.hidden && <span className="blog-hidden">{m.blog_hidden()}</span>}
            </li>
          ))}
        </ul>
      )}
    </main>
  )
}

/** A language by its name in the page's own: "Czech" on an English page. From
    the catalogue, not Intl.DisplayNames, whose words differ between the build's
    runtime and the browser ("Angličtina" and "angličtina"), which React then
    finds in the file as a different page. */
const languageName = (lang: PostLang) => ({ en: m.blog_lang_en, cs: m.blog_lang_cs })[lang]()
