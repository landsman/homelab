// The pictures in the blog's posts, all served from /assets/blog/. Those of our
// own lie beside their post in content/blog/<year>/ and are copied from there.
// The rest belong to somebody else: the YouTube
// videos' thumbnails, and photos from Wikimedia Commons. Fetched when the site
// is built and written into the build; nothing of them is in the repo. A reader
// gets them from the site, so the page asks YouTube for nothing until play is
// pressed (src/features/blog/youtube.tsx), and Wikimedia for nothing at all
// (src/features/blog/photo-hint.tsx). Each is fetched once per machine: kept in
// node_modules/.cache after that.
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { basename, dirname } from 'node:path'
import { fileURLToPath } from 'node:url'
import type { Plugin } from 'vite'
import { commonsPhoto, youtubeThumbnail } from '../src/app/assets.ts'

const POSTS = fileURLToPath(new URL('../content/blog/', import.meta.url))
const CACHE = fileURLToPath(new URL('../node_modules/.cache/post-pictures', import.meta.url))

/** The videos in a post's source that show YouTube's thumbnail: every
    <YouTube id="…"> without a poster of its own. */
export const videoIds = (source: string): string[] =>
  [...source.matchAll(/<YouTube\b[^>]*>/g)]
    .map(([tag]) => tag)
    .filter(tag => !/\bposter=/.test(tag))
    .flatMap(tag => /\bid="([A-Za-z0-9_-]{11})"/.exec(tag)?.[1] ?? [])

/** The photos from Wikimedia Commons in a post's source: every
    <PhotoHint commons="…">, by the number of the photo's page there. */
export const commonsIds = (source: string): string[] =>
  [...source.matchAll(/<PhotoHint\b[^>]*?\bcommons="(\d+)"/g)].flatMap(([, id]) => id ?? [])

/** The pictures lying beside the posts: each one's address on the site, and its
    file. The address has no year in it, like a post's, so no two share a name. */
export function ownPictures(files: string[]): Map<string, string> {
  const pictures = new Map<string, string>()
  for (const file of files.filter(file => /^\d{4}\/[^/]+\.(jpg|png|webp)$/.test(file))) {
    const path = `/assets/blog/${basename(file)}`
    if (pictures.has(path)) throw new Error(`blog: two pictures are named ${basename(file)}`)
    pictures.set(path, file)
  }
  return pictures
}

/** The pictures a post names as lying beside it that do not: a typo, or a file
    type the build does not take. */
export const missingPictures = (source: string, own: Map<string, string>): string[] =>
  [...source.matchAll(/\/assets\/blog\/[^/\s"')]+\.\w+/g)]
    .map(([path]) => path)
    .filter(path => !own.has(path))

/** A picture of ours as the page needs it before it arrives: its size, which
    holds its place, and a blur of it, a few hundred bytes to put in the HTML. A
    JPEG only: the blur stays behind the picture, and another type may be
    see-through. Nothing for a picture that is not beside a post. */
export async function pictureHint(path: string) {
  const file = ownPictures(readdirSync(POSTS, { recursive: true, encoding: 'utf8' })).get(path)
  if (!file) return
  const image = new Bun.Image(readFileSync(POSTS + file))
  const { width, height, format } = await image.metadata()
  return { width, height, ...(format === 'jpeg' && { dataBlur: await image.placeholder() }) }
}

const readOwn = () => {
  const files = readdirSync(POSTS, { recursive: true, encoding: 'utf8' })
  const own = ownPictures(files)
  for (const file of files.filter(file => file.endsWith('.mdx'))) {
    const missing = missingPictures(readFileSync(POSTS + file, 'utf8'), own)
    if (missing.length) throw new Error(`blog: ${file} names ${missing.join(', ')}, not beside it`)
  }
  return own
}

/** Every picture to fetch for the posts: its address on the site, and how to get it. */
const allPictures = () =>
  new Map(
    readdirSync(POSTS, { recursive: true, encoding: 'utf8' })
      .filter(file => file.endsWith('.mdx'))
      .map(file => readFileSync(POSTS + file, 'utf8'))
      .flatMap(source => [
        ...videoIds(source).map(id => [youtubeThumbnail(id), () => fromYouTube(id)] as const),
        ...commonsIds(source).map(id => [commonsPhoto(id), () => fromCommons(id)] as const),
      ])
  )

/**
 * A thumbnail's bytes: the 1280×720 one where YouTube made it, else the
 * 480×360 every video has (letterboxed; the frame crops it to 16:9). The same
 * public address YouTube's own pages load it from; no API key involved.
 */
async function fromYouTube(id: string): Promise<Response> {
  for (const size of ['maxresdefault', 'hqdefault']) {
    const response = await fetch(`https://i.ytimg.com/vi/${id}/${size}.jpg`)
    if (response.ok) return response
  }
  throw new Error(`youtube: no thumbnail for video ${id}, is the id right?`)
}

/** A photo's bytes, 1280 px wide: Commons' API gives the address of that size. */
async function fromCommons(id: string): Promise<Response> {
  // Wikimedia refuses a client that does not name itself.
  const headers = { 'User-Agent': 'static-site-build/1.0' }
  const api = `https://commons.wikimedia.org/w/api.php?action=query&format=json&prop=imageinfo&iiprop=url&iiurlwidth=1280&pageids=${id}`
  const info = await fetch(api, { headers })
  if (!info.ok) throw new Error(`commons: ${info.status} asking for photo ${id}`)
  const { query } = (await info.json()) as {
    query?: { pages?: Record<string, { imageinfo?: { thumburl?: string }[] }> }
  }
  const url = query?.pages?.[id]?.imageinfo?.[0]?.thumburl
  if (!url) throw new Error(`commons: no photo on page ${id}, is the number right?`)
  const response = await fetch(url, { headers })
  if (!response.ok) throw new Error(`commons: ${response.status} fetching photo ${id}`)
  return response
}

async function picture(path: string, get: () => Promise<Response>): Promise<Uint8Array> {
  const cached = CACHE + path
  if (existsSync(cached)) return readFileSync(cached)
  const bytes = new Uint8Array(await (await get()).arrayBuffer())
  mkdirSync(dirname(cached), { recursive: true })
  writeFileSync(cached, bytes)
  return bytes
}

export function postPicturesPlugin(): Plugin {
  return {
    name: 'post-pictures',
    // `make dev`: answered from the cache, fetched on first ask.
    configureServer(server) {
      server.middlewares.use(async (request, response, next) => {
        const path = request.url ?? ''
        if (!path.startsWith('/assets/blog/')) return next()
        try {
          const own = readOwn().get(path)
          if (own) {
            response.setHeader('Content-Type', Bun.file(own).type)
            return response.end(readFileSync(POSTS + own))
          }
          const get = allPictures().get(path)
          if (!get) return next()
          response.setHeader('Content-Type', 'image/jpeg')
          response.end(await picture(path, get))
        } catch (error) {
          next(error)
        }
      })
    },
    // A build: into the files the browser is served. One that cannot be
    // fetched stops the build, rather than shipping an empty frame.
    applyToEnvironment: environment => environment.name === 'client',
    async generateBundle() {
      for (const [path, file] of readOwn())
        this.emitFile({
          type: 'asset',
          fileName: path.slice(1),
          source: readFileSync(POSTS + file),
        })
      for (const [path, get] of allPictures())
        this.emitFile({
          type: 'asset',
          fileName: path.slice(1),
          source: await picture(path, get),
        })
    },
  }
}
