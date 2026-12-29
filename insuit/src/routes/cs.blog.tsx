import { createFileRoute } from '@tanstack/react-router'
import { BlogPage } from '@/features/blog/blog-page'
import { listHead } from '@/features/blog/post-head'

// The same list, the page around it in Czech (localeAt, app/routes.ts).
export const Route = createFileRoute('/cs/blog')({
  head: () => listHead('cs'),
  component: BlogPage,
})
