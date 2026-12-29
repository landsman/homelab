import { expect, test } from 'vitest'
import { commonsIds, missingPictures, ownPictures, videoIds } from '../../vite/post-pictures.ts'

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

test('a picture beside a post is served without the year, and no two share a name', () => {
  expect([
    ...ownPictures(['2023', '2023/cash.mdx', '2023/cash.jpg', '2023/drafts/x.jpg', 'y.png']),
  ]).toEqual([['/assets/blog/cash.jpg', '2023/cash.jpg']])
  expect(() => ownPictures(['2023/cash.jpg', '2026/cash.jpg'])).toThrow('cash.jpg')
})

test('a picture a post names and does not have is found out, a fetched one is not ours', () => {
  const own = ownPictures(['2023/cash.jpg'])
  const post = `image: /assets/blog/cash.jpg
![One](/assets/blog/cash.jpeg 'Caption')
![Two](/assets/blog/youtube/DLzxrzFCyOs.jpg)`
  expect(missingPictures(post, own)).toEqual(['/assets/blog/cash.jpeg'])
})
