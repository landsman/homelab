import { renderToStaticMarkup } from 'react-dom/server'
import { expect, test } from 'vitest'
import { Postscript } from '@/features/blog/postscript'

test('a postscript says what it is and when it was written', () => {
  const html = renderToStaticMarkup(
    <Postscript day="2026-12-29">
      <p>It ended.</p>
    </Postscript>
  )
  expect(html).toContain('aria-label="Postscript"')
  expect(html).toContain('<time dateTime="2026-12-29">December 29, 2026</time>')
  expect(html).toContain('<p>It ended.</p>')
})
