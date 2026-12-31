import { expect, test } from 'vitest'
import { nbsp, sentences, shownTitle } from '@/features/blog/nbsp'

const NB = '\u00A0'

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

test.each([
  ['Přišla vám výzva od „České komory živnostníků“?', 'Neplaťte ji'],
  ['„Zaplaťte!“', 'Neplaťte'],
  ['Vážně?!', 'Ano'],
  ['Počkat…', 'Co to je'],
  ['Neplaťte.', `V${NB}lese je klid`],
  ['Ne!', 'Ne!', 'Ne!'],
])('a title is split after each sentence: %s', (...parts) => {
  expect(sentences(parts.join(' '))).toEqual(parts)
})

test.each([
  'Hello',
  'Zákaz ohňostrojů od 31. prosince',
  'Založte si firmu s. r. o. za jeden den',
  'Kauza tzv. katalogových firem',
  'Podvody, např. falešné faktury',
  'React vs. Vue',
  'Rozhovor: Ing. Nováka se ptáme na daně',
  'Node.js 24.1 je venku',
  'Yahoo! je zpět',
  `Neplaťte.${NB}Nikdy`,
])('a title of one sentence stays whole: %s', title => {
  expect(sentences(title)).toEqual([title])
})
