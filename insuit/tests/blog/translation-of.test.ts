import { expect, test } from 'vitest'
import type { PostMeta } from '@/features/blog/post.types'
import { translationOf } from '@/features/blog/posts'

const post = (slug: string, translation: string, hidden?: true): PostMeta => ({
  slug,
  translation,
  title: slug,
  description: slug,
  lang: slug === 'hello' ? 'en' : 'cs',
  published: '2026-01-02',
  ...(hidden && { hidden }),
})

test('a hidden translation is offered from a hidden post only', () => {
  const [hello, ahoj] = [post('hello', 'ahoj'), post('ahoj', 'hello')]
  expect(translationOf(hello, [hello, ahoj])).toBe(ahoj)
  const secret = post('ahoj', 'hello', true)
  expect(translationOf(hello, [hello, secret])).toBeUndefined()
  const draft = post('hello', 'ahoj', true)
  expect(translationOf(draft, [draft, secret])).toBe(secret)
  expect(translationOf(secret, [hello, secret])).toBe(hello)
})
