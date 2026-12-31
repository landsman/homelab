import { expect, test } from 'vitest'
import { rehypePictureHints } from '@plugins/blog'

const img = (src: string) => ({
  type: 'element',
  tagName: 'img',
  properties: { src } as Record<string, unknown>,
})

test('a picture of ours gets its size, a photo its blur too, and a remote one neither', async () => {
  const photo = img('/assets/blog/ceska-komora-zivnostniku.jpg')
  const drawing = img('/assets/blog/ceska-komora-zivnostniku-dopis.webp')
  const remote = img('https://example.com/a.jpg')
  await rehypePictureHints()({
    type: 'root',
    children: [{ type: 'element', tagName: 'figure', children: [photo] }, drawing, remote],
  })
  expect(photo.properties).toMatchObject({ width: 1200, height: 630 })
  expect(photo.properties.dataBlur).toMatch(/^data:image\//)
  expect(drawing.properties).toMatchObject({ width: 1200, height: 1431 })
  expect(drawing.properties).not.toHaveProperty('dataBlur')
  expect(remote.properties).toEqual({ src: 'https://example.com/a.jpg' })
})
