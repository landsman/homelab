import { createFileRoute } from '@tanstack/react-router'
import { BlogPage } from '@/features/blog/blog-page'
import { listHead } from '@/features/blog/post-head'

export const Route = createFileRoute('/blog')({
  head: () => listHead('en'),
  component: BlogPage,
})
