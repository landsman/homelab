import { Fragment, Suspense } from 'react'
import { Link } from '@tanstack/react-router'
import { POST_ROUTES } from '@/app/routes'
import { POST_COMPONENTS } from '@/features/blog/components'
import { sentences, shownTitle } from '@/features/blog/nbsp'
import type { PostMeta } from '@/features/blog/post.types'
import { formatDate, translationOf, usePostBody } from '@/features/blog/posts'
import { UpdatedDate } from '@/features/blog/updated-date'
import { m } from '@/paraglide/messages.js'

export function PostPage({ post }: { post: PostMeta }) {
  const Body = usePostBody(post.slug)
  const other = translationOf(post)
  const toOther = other && m.blog_translation({}, { locale: other.lang })
  return (
    <main className="wrapper">
      {/* The post's own language, which a screen reader reads it in; the page
          around it is the site's. */}
      <article className="blog-post" lang={post.lang}>
        <h1>
          {/* A box each (blog.css), so a title breaks between its sentences first. */}
          {sentences(shownTitle(post)).map((sentence, at) => (
            <Fragment key={at}>
              {at > 0 && ' '}
              <span>{sentence}</span>
            </Fragment>
          ))}
        </h1>
        <div className="blog-date">
          <p>
            <time dateTime={post.published}>{formatDate(post.published)}</time>
            {post.updated && (
              <>
                {' · '}
                <UpdatedDate day={post.updated} />
              </>
            )}
          </p>
          {other && (
            // Named in the language it leads to, for whoever reads that one.
            <Link
              to={POST_ROUTES[other.lang]}
              params={{ slug: other.slug }}
              className="blog-translation"
              lang={other.lang}
              hrefLang={other.lang}
              aria-label={toOther}
              data-tooltip={toOther}
            >
              <span className="icon-language" aria-hidden="true" />
            </Link>
          )}
        </div>
        <div className="content">
          <Suspense>
            <Body components={POST_COMPONENTS} />
          </Suspense>
        </div>
      </article>
    </main>
  )
}
