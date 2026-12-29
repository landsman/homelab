import { canonical, pageMeta } from '@/app/page-meta'
import { postPath } from '@/app/routes'
import { POST_LANGS, type PostMeta } from '@/features/blog/post.types'
import { m } from '@/paraglide/messages.js'
import styles from '@/styles/components/blog.css?url'

/** A post's <head>, for the route of either language. */
export function postHead(post?: PostMeta) {
  // No post, no data: the root's "page not found" tags stay.
  if (!post) return {}
  const path = postPath(post)
  return {
    meta: pageMeta({
      // Its language is named, not asked for: a link to it may be loading this
      // ahead, from a page in the other one.
      title: m.blog_post_title({ title: post.title }, { locale: post.lang }),
      description: post.description,
      path,
      type: 'article',
      locale: POST_LANGS[post.lang],
      image: post.image,
      published: post.published,
      updated: post.updated,
      hidden: post.hidden,
    }),
    links: [...(post.hidden ? [] : [canonical(path)]), { rel: 'stylesheet', href: styles }],
  }
}
