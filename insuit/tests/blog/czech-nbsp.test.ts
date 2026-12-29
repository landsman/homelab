import { expect, test } from 'vitest'
import { nbsp, shownTitle } from '@/features/blog/nbsp'
import { rehypeCzechNbsp } from '@plugins/blog'

const NB = '\u00A0'
const front = (lang: string) => ({ value: `---\nlang: ${lang}\npublished: 2026-01-01\n---\n` })
const text = (value: string) => ({ type: 'text', value })
const el = (tagName: string, ...children: { type: string }[]) => ({
  type: 'element',
  tagName,
  children,
})

test('a one-letter word holds on to the word after it, in a chain too', () => {
  expect(nbsp('jdu a v lese i u řeky')).toBe(`jdu a${NB}v${NB}lese i${NB}u${NB}řeky`)
  expect(nbsp('V lese, (s ní) a „z bankomatu“')).toBe(
    `V${NB}lese, (s${NB}ní) a${NB}„z${NB}bankomatu“`
  )
})

test('a letter inside a word, or one without a word after it, stays as it is', () => {
  expect(nbsp('Ano, kvas je ve skle')).toBe('Ano, kvas je ve skle')
  expect(nbsp('typ B a')).toBe('typ B a')
})

test('the title is shown with no-break spaces in Czech, as written in English', () => {
  expect(shownTitle({ title: 'Peníze z bankomatu', lang: 'cs' })).toBe(`Peníze z${NB}bankomatu`)
  expect(shownTitle({ title: 'A day in a life', lang: 'en' })).toBe('A day in a life')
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
