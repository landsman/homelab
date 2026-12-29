import { expect, test } from 'vitest'
import { checkTranslations, checkUnique, parsePost } from '@plugins/blog'

const front = (lines: string) => `---\n${lines}\n---\n\nBody with **bold**.\n`
const valid = 'title: Hello: again\ndescription: First.\nlang: cs\npublished: 2026-10-06'

test('the path gives the slug, the front matter the rest', () => {
  // Only the first colon splits, so a title may hold one.
  expect(parsePost('2026/hello.mdx', front(valid))).toEqual({
    slug: 'hello',
    title: 'Hello: again',
    description: 'First.',
    lang: 'cs',
    published: '2026-10-06',
  })
  expect(parsePost('2026/hello.mdx', front(`${valid}\nupdated: 2026-11-01`)).updated).toBe(
    '2026-11-01'
  )
  expect(parsePost('2026/hello.mdx', front(`${valid}\nhidden: true`)).hidden).toBe(true)
  expect(parsePost('2026/hello.mdx', front(`${valid}\ntranslation: ahoj`)).translation).toBe('ahoj')
  const image = 'image: /assets/blog/hello.jpg\nimageAlt: A pug.'
  expect(parsePost('2026/hello.mdx', front(`${valid}\n${image}`)).image).toEqual({
    src: '/assets/blog/hello.jpg',
    alt: 'A pug.',
  })
})

test('a post that breaks a rule stops the build, saying which', () => {
  const fails = (file: string, lines: string, message: string) =>
    expect(() => parsePost(file, front(lines))).toThrow(message)

  fails('hello.mdx', valid, 'content/blog/<year>/<slug>.mdx')
  fails('2026/Hello.mdx', valid, 'lowercase letters')
  fails('2026/a.mdx', 'title: A\nlang: en\npublished: 2026-10-06', 'no description')
  fails('2026/a.mdx', valid.replace('2026-10-06', '6. 10. 2026'), 'not YYYY-MM-DD')
  fails('2025/a.mdx', valid, 'so it goes in 2026/')
  fails('2026/a.mdx', `${valid}\nupdated: 2026-10-01`, 'not after it was published')
  fails('2026/a.mdx', valid.replace('lang: cs', 'lang: de'), 'not one of en, cs')
  fails('2026/a.mdx', `${valid}\nhidden: yes`, 'leave it out, or say true')
  fails('2026/a.mdx', `${valid}\nimage: /assets/blog/a.jpg`, 'both image and imageAlt')
  fails('2026/a.mdx', `${valid}\nimage: a.jpg\nimageAlt: A.`, 'not a path under /assets/')
  fails('2026/a.mdx', `${valid}\ntranslation: Ahoj.mdx`, "not a post's name")
  expect(() => parsePost('2026/a.mdx', 'Just text.')).toThrow('no front matter')
})

test('two posts of one name, in any years, stop the build', () => {
  const hello = parsePost('2026/hello.mdx', front(valid))
  expect(() => checkUnique([hello, { ...hello, published: '2027-01-01' }])).toThrow(
    'two posts are named hello.mdx'
  )
})

test('a translation is a post in another language that names this one back', () => {
  const cs = parsePost('2026/ahoj.mdx', front(`${valid}\ntranslation: hello`))
  const en = { ...cs, slug: 'hello', lang: 'en' as const, translation: 'ahoj' }
  expect(checkTranslations([cs, en])).toEqual([cs, en])
  expect(() => checkTranslations([cs])).toThrow("ahoj's translation is hello, and there is none")
  expect(() => checkTranslations([cs, { ...en, lang: 'cs' }])).toThrow('are both cs')
  expect(() => checkTranslations([cs, { ...en, translation: undefined }])).toThrow(
    'hello does not name ahoj as its translation'
  )
})
