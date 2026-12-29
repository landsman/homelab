import { renderToStaticMarkup } from 'react-dom/server'
import { expect, test } from 'vitest'
import { YouTube } from '@/features/blog/youtube'

// What the page holds until play is pressed. The press itself needs a browser:
// tests/e2e/blog/blog.spec.ts.
test('nothing of YouTube is in the page before play is pressed', () => {
  const html = renderToStaticMarkup(<YouTube id="DLzxrzFCyOs" title="A song" />)
  expect(html).toContain('aria-label="Play the video: A song"')
  expect(html).not.toContain('<iframe')
  expect(html).not.toMatch(/youtube(-nocookie)?\.com|ytimg/)
})

test("the picture is the video's thumbnail from the site, or the poster it is given", () => {
  const thumbnail = renderToStaticMarkup(<YouTube id="DLzxrzFCyOs" title="A song" />)
  expect(thumbnail).toContain('src="/assets/blog/youtube/DLzxrzFCyOs.jpg"')
  const poster = renderToStaticMarkup(
    <YouTube id="DLzxrzFCyOs" title="A song" poster="/assets/blog/song.jpg" />
  )
  expect(poster).toContain('src="/assets/blog/song.jpg"')
  expect(poster).not.toContain('DLzxrzFCyOs.jpg')
})
