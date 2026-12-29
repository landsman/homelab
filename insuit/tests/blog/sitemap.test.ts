import { expect, test } from 'vitest'
import { sitemaps } from '@plugins/sitemap'

const post = (slug: string, published: string, updated?: string) => ({
  slug,
  published,
  updated,
  title: slug,
  description: slug,
  lang: 'en' as const,
})

test('the index links each sitemap, robots.txt the index, all on the given site', () => {
  const files = sitemaps('https://example.com', [])
  expect(files['sitemap.xml']).toContain('<loc>https://example.com/sitemap-pages.xml</loc>')
  expect(files['sitemap.xml']).toContain('<loc>https://example.com/sitemap-blog.xml</loc>')
  expect(files['robots.txt']).toContain('Sitemap: https://example.com/sitemap.xml')
})

test("the blog's sitemap dates each post by its last change, the list by the newest", () => {
  const blog = sitemaps('https://example.com', [
    post('older', '2026-01-02', '2026-05-06'),
    post('newer', '2026-03-04'),
  ])['sitemap-blog.xml']
  // The older post was updated after the newer came out.
  // Not closed with </url>: the list names its other language next (the test below).
  expect(blog).toContain('<url><loc>https://example.com/blog</loc><lastmod>2026-05-06</lastmod>')
  expect(blog).toContain(
    '<url><loc>https://example.com/blog/older</loc><lastmod>2026-05-06</lastmod></url>'
  )
  expect(blog).toContain('<loc>https://example.com/blog/newer</loc>')
})

test("the pages' sitemap leaves out the CV, which asks search engines to stay out", () => {
  expect(sitemaps('https://example.com', [])['sitemap-pages.xml']).not.toContain('/cv<')
})

test('a Czech post is listed at its Czech address', () => {
  const blog = sitemaps('https://example.com', [{ ...post('cesky', '2026-01-02'), lang: 'cs' }])[
    'sitemap-blog.xml'
  ]
  expect(blog).toContain('<loc>https://example.com/cs/blog/cesky</loc>')
})

test('a hidden post is in no sitemap', () => {
  const blog = sitemaps('https://example.com', [{ ...post('secret', '2026-01-02'), hidden: true }])[
    'sitemap-blog.xml'
  ]
  expect(blog).not.toContain('secret')
})

test('a post and its translation each name both addresses, by language', () => {
  const blog = sitemaps('https://example.com', [
    { ...post('hello', '2026-01-02'), translation: 'ahoj' },
    { ...post('ahoj', '2026-01-02'), lang: 'cs', translation: 'hello' },
    post('alone', '2026-01-02'),
  ])['sitemap-blog.xml']
  const link = (lang: string, path: string) =>
    `<xhtml:link rel="alternate" hreflang="${lang}" href="https://example.com${path}"/>`
  const [en, cs, other] = [
    link('en', '/blog/hello'),
    link('cs', '/cs/blog/ahoj'),
    link('x-default', '/blog/hello'),
  ]
  // English is also the page for a reader of neither language.
  expect(blog).toContain(`/blog/hello</loc><lastmod>2026-01-02</lastmod>${en}${cs}${other}</url>`)
  expect(blog).toContain(`/cs/blog/ahoj</loc><lastmod>2026-01-02</lastmod>${cs}${en}${other}</url>`)
  expect(blog).toContain(
    '<url><loc>https://example.com/blog/alone</loc><lastmod>2026-01-02</lastmod></url>'
  )
})

test('a translation that is hidden is named by neither', () => {
  const blog = sitemaps('https://example.com', [
    { ...post('hello', '2026-01-02'), translation: 'ahoj' },
    { ...post('ahoj', '2026-01-02'), lang: 'cs', translation: 'hello', hidden: true },
  ])['sitemap-blog.xml']
  expect(blog).not.toContain('/cs/blog/ahoj')
  expect(blog).toContain(
    '<url><loc>https://example.com/blog/hello</loc><lastmod>2026-01-02</lastmod></url>'
  )
})

test('the list is listed in each language, each naming both and English as the default', () => {
  const blog = sitemaps('https://example.com', [])['sitemap-blog.xml']
  const link = (lang: string, path: string) =>
    `<xhtml:link rel="alternate" hreflang="${lang}" href="https://example.com${path}"/>`
  const [en, cs, other] = [link('en', '/blog'), link('cs', '/cs/blog'), link('x-default', '/blog')]
  expect(blog).toContain(`<loc>https://example.com/blog</loc>${en}${cs}${other}</url>`)
  expect(blog).toContain(`<loc>https://example.com/cs/blog</loc>${cs}${en}${other}</url>`)
})
