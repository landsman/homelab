import { expect, test } from 'vitest'
import { rehypeHeadingAnchors } from '../../vite/blog.ts'

const heading = (value: string) => ({
  type: 'element',
  tagName: 'h2',
  children: [{ type: 'text', value }],
})

test('a heading takes the anchor written after it, and loses it from its text', () => {
  const tree = { type: 'root', children: [heading('You breathe it [#health]'), heading('Plain')] }
  rehypeHeadingAnchors()(tree)
  expect(tree.children).toEqual([
    {
      type: 'element',
      tagName: 'h2',
      properties: { id: 'health' },
      children: [
        {
          type: 'element',
          tagName: 'a',
          properties: { href: '#health' },
          children: [{ type: 'text', value: 'You breathe it' }],
        },
      ],
    },
    heading('Plain'),
  ])
})

test('two headings of one name stop the build', () => {
  const tree = { type: 'root', children: [heading('One [#same]'), heading('Two [#same]')] }
  expect(() => rehypeHeadingAnchors()(tree)).toThrow('#same')
})
