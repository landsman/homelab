import { createFileRoute } from '@tanstack/react-router'
import { ROUTES } from '@/app/routes'
import { postHead } from '@/features/blog/post-head'
import { PostPage } from '@/features/blog/post-page'
import { loadPost } from '@/features/blog/posts'

export const Route = createFileRoute('/blog_/$slug')({
  // The footer's Back leads to the list, not home.
  staticData: { up: ROUTES.blog },
  loader: ({ params }) => loadPost(params.slug, 'en'),
  head: ({ loaderData }) => postHead(loaderData),
  component: () => <PostPage post={Route.useLoaderData()} />,
})
