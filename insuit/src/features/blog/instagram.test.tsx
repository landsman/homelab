import { renderToStaticMarkup } from 'react-dom/server'
import { expect, test } from 'vitest'
import { Instagram } from '@/features/blog/instagram'

// What the page holds until the button is pressed. The press itself needs a
// browser: tests/e2e/blog/blog.spec.ts.
const BLUR = 'data:image/webp;base64,AAAA'

test('nothing of Instagram is in the page before the button is pressed', () => {
  const html = renderToStaticMarkup(<Instagram id="abc123" title="A cash machine" blur={BLUR} />)
  expect(html).not.toContain('<iframe')
  expect(html).not.toContain('instagram.com')
})

test('the button is named by the post, whose title shows too', () => {
  const html = renderToStaticMarkup(<Instagram id="abc123" title="A cash machine" />)
  expect(html).toContain('aria-label="Show the Instagram post: A cash machine"')
  expect(html).toContain('>A cash machine</span>')
})

test('the blurred picture shows when the post has one, with no name of its own', () => {
  const html = renderToStaticMarkup(<Instagram id="abc123" title="A cash machine" blur={BLUR} />)
  expect(html).toContain(`src="${BLUR}"`)
  expect(html).toContain('alt=""')
  expect(renderToStaticMarkup(<Instagram id="abc123" title="A cash machine" />)).not.toContain(
    '<img'
  )
})
