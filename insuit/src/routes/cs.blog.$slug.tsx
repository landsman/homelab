import { createFileRoute } from '@tanstack/react-router'
import { ROUTES } from '@/app/routes'
import { postHead } from '@/features/blog/post-head'
import { PostPage } from '@/features/blog/post-page'
import { loadPost } from '@/features/blog/posts'

// A post written in Czech: the page around it is Czech too (localeAt,
// app/routes.ts).
export const Route = createFileRoute('/cs/blog/$slug')({
  // One list holds the posts of both languages.
  staticData: { up: ROUTES.blog },
  loader: ({ params }) => loadPost(params.slug, 'cs'),
  head: ({ loaderData }) => postHead(loaderData),
  component: () => <PostPage post={Route.useLoaderData()} />,
})
