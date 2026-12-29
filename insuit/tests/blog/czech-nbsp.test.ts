import { expect, test } from 'vitest'
import { rehypeCzechNbsp } from '@plugins/blog'

const NB = '\u00A0'
const front = (lang: string) => ({ value: `---\nlang: ${lang}\npublished: 2026-01-01\n---\n` })
const text = (value: string) => ({ type: 'text', value })
const el = (tagName: string, ...children: { type: string }[]) => ({
  type: 'element',
  tagName,
  children,
})

test("a Czech post's prose gets them, up to an element that follows, but not its code", () => {
  const tree = el(
    'root',
    el('p', text('Jdu v '), el('a', text('les')), text(' a pak')),
    el('p', el('code', text('a b'))),
    el('pre', el('code', text('k x')))
  )
  rehypeCzechNbsp()(tree, front('cs'))
  expect(tree).toEqual(
    el(
      'root',
      el('p', text(`Jdu v${NB}`), el('a', text('les')), text(` a${NB}pak`)),
      el('p', el('code', text('a b'))),
      el('pre', el('code', text('k x')))
    )
  )
})

test("a component's props keep what the post wrote", () => {
  const prop = { type: 'mdxJsxAttribute', name: 'title', value: 'v lese' }
  const component = { type: 'mdxJsxFlowElement', name: 'YouTube', attributes: [prop] }
  const tree = el('root', component)
  rehypeCzechNbsp()(tree, front('cs'))
  expect(prop.value).toBe('v lese')
})

test('an English post is left as it is', () => {
  const tree = el('root', el('p', text('a cat in a box')))
  rehypeCzechNbsp()(tree, front('en'))
  expect(tree).toEqual(el('root', el('p', text('a cat in a box'))))
})
