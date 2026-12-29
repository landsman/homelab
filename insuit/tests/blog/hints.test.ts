import { readdirSync, readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { expect, test } from 'vitest'

const DIR = fileURLToPath(new URL('../../content/blog/', import.meta.url))

// A <Hint> is one box, and a line may break right after it (blog.css).
test('no post leaves punctuation outside a <Hint>, to start a line on its own', () => {
  const posts = readdirSync(DIR, { recursive: true, encoding: 'utf8' }).filter(file =>
    file.endsWith('.mdx')
  )
  expect(posts.length).toBeGreaterThan(0)
  const loose = posts.filter(file => /<\/Hint>[.,;:!?)]/.test(readFileSync(DIR + file, 'utf8')))
  expect(loose).toEqual([])
})
