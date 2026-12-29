import { readdirSync, readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { expect, test } from 'vitest'

const DIR = fileURLToPath(new URL('../../content/blog/', import.meta.url))
const FIRST = ['lang', 'hidden', 'published']

test('every post opens with lang, hidden when it is, and published, in that order', () => {
  const posts = readdirSync(DIR, { recursive: true, encoding: 'utf8' }).filter(file =>
    file.endsWith('.mdx')
  )
  expect(posts.length).toBeGreaterThan(0)
  for (const file of posts) {
    const [, matter] = readFileSync(DIR + file, 'utf8').split(/^---$/m)
    const keys = [...matter.matchAll(/^(\w+):/gm)].map(([, key]) => key)
    const first = FIRST.filter(key => keys.includes(key))
    expect(keys.slice(0, first.length), file).toEqual(first)
  }
})
