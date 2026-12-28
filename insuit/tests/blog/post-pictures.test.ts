import { expect, test } from 'vitest'
import { commonsIds, videoIds } from '../../vite/post-pictures.ts'

test('the build fetches a thumbnail for each video without a poster of its own', () => {
  const post = `
<YouTube id="DLzxrzFCyOs" title="One" />
<YouTube title="Two" id="dQw4w9WgXcQ" poster="/assets/two.jpg" />
<YouTube
  title="Three"
  id="abcdefghijk"
/>`
  expect(videoIds(post)).toEqual(['DLzxrzFCyOs', 'abcdefghijk'])
})

test('the build fetches the photo behind each PhotoHint, wrapped over lines or not', () => {
  const post = `
Orange <PhotoHint commons="132801566" alt="A > b" title="One">with smoke</PhotoHint>.
<PhotoHint
  alt="Two"
  commons="42"
>two</PhotoHint>`
  expect(commonsIds(post)).toEqual(['132801566', '42'])
})
