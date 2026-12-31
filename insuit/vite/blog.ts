// The blog's posts are MDX files in content/blog/<year>/, markdown that takes
// JSX. The year is the files' order only: a post's address is its name alone,
// /blog/<slug>, or /cs/blog/<slug> for a Czech one.
// @mdx-js/rollup compiles each into a component of its own, so each post is a
// chunk of its own and no MDX compiler reaches the browser. Vite compiles a
// file again only when it changes. Added here is `?meta`, a post's front matter
// as a module of its own, for the list, so the list carries no post's text
// (src/features/blog/posts.ts).
import { readdirSync, readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import mdx from '@mdx-js/rollup'
import rehypeShiki, { type RehypeShikiOptions } from '@shikijs/rehype'
import remarkFrontmatter from 'remark-frontmatter'
import rehypeUnwrapImages from 'rehype-unwrap-images'
import remarkGfm from 'remark-gfm'
import type { Plugin } from 'vite'
import { pictureHint } from './post-pictures.ts'
import { nbsp } from '../src/features/blog/nbsp.ts'
import { POST_LANGS, type PostLang, type PostMeta } from '../src/features/blog/post.types.ts'

const DIR = fileURLToPath(new URL('../content/blog/', import.meta.url))
const REQUIRED = ['title', 'description', 'lang', 'published'] as const
const DAY = /^\d{4}-\d{2}-\d{2}$/
const SLUG = /^[a-z0-9]+(-[a-z0-9]+)*$/
const FRONT_MATTER = /^---\n([\s\S]*?)\n---\n/

/**
 * A post's front matter, from its path under content/blog/ (`2026/hello.mdx`)
 * and its source: `key: value` lines between `---` fences. Every one of
 * REQUIRED has to be there, and the folder has to be the year it was
 * published, so a post that breaks either stops the build instead of shipping.
 */
export function parsePost(file: string, source: string): PostMeta {
  const [, year, slug] = /^(\d{4})\/([^/]+)\.mdx$/.exec(file) ?? []
  if (!slug) throw new Error(`blog: ${file} — a post goes in content/blog/<year>/<slug>.mdx`)
  // The name is the address, and goes into the sitemap's XML as it is.
  if (!SLUG.test(slug))
    throw new Error(`blog: ${file} — name a post in lowercase letters, digits and dashes`)
  const match = FRONT_MATTER.exec(source)
  if (!match) throw new Error(`blog: ${file} has no front matter`)

  const fields = new Map(
    match[1].split('\n').map(line => {
      const colon = line.indexOf(':')
      return [line.slice(0, colon).trim(), line.slice(colon + 1).trim()] as const
    })
  )
  const missing = REQUIRED.filter(field => !fields.get(field))
  if (missing.length) throw new Error(`blog: ${file} has no ${missing.join(', ')}`)

  const published = fields.get('published')!
  const updated = fields.get('updated') || undefined
  for (const [field, day] of [
    ['published', published],
    ['updated', updated],
  ] as const)
    if (day !== undefined && !DAY.test(day))
      throw new Error(`blog: ${file}'s ${field} is ${day}, not YYYY-MM-DD`)
  if (!published.startsWith(year))
    throw new Error(
      `blog: ${file} was published ${published}, so it goes in ${published.slice(0, 4)}/`
    )
  if (updated && updated <= published)
    throw new Error(`blog: ${file} is updated ${updated}, not after it was published`)

  const hidden = fields.get('hidden')
  if (hidden !== undefined && hidden !== 'true')
    throw new Error(`blog: ${file}'s hidden is ${hidden}; leave it out, or say true`)

  const image = fields.get('image')
  const imageAlt = fields.get('imageAlt')
  if (!image !== !imageAlt)
    throw new Error(`blog: ${file} needs both image and imageAlt, or neither`)
  if (image && !image.startsWith('/assets/'))
    throw new Error(`blog: ${file}'s image is ${image}, not a path under /assets/`)

  const lang = fields.get('lang')!
  if (!(lang in POST_LANGS))
    throw new Error(
      `blog: ${file}'s lang is ${lang}, not one of ${Object.keys(POST_LANGS).join(', ')}`
    )

  const translation = fields.get('translation') || undefined
  if (translation && !SLUG.test(translation))
    throw new Error(`blog: ${file}'s translation is ${translation}, not a post's name`)

  return {
    slug,
    title: fields.get('title')!,
    description: fields.get('description')!,
    lang: lang as PostLang,
    published,
    ...(updated && { updated }),
    ...(image && imageAlt && { image: { src: image, alt: imageAlt } }),
    ...(hidden && { hidden: true }),
    ...(translation && { translation }),
  }
}

/** Two posts of one name would be one address, whatever their years. */
export function checkUnique(posts: PostMeta[]): PostMeta[] {
  const seen = new Set<string>()
  for (const { slug } of posts) {
    if (seen.has(slug)) throw new Error(`blog: two posts are named ${slug}.mdx`)
    seen.add(slug)
  }
  return posts
}

/**
 * A translation names a post in another language that names it back, so the
 * two link each other and a search engine sees one post in two languages.
 */
export function checkTranslations(posts: PostMeta[]): PostMeta[] {
  for (const post of posts) {
    if (!post.translation) continue
    const other = posts.find(({ slug }) => slug === post.translation)
    if (!other)
      throw new Error(`blog: ${post.slug}'s translation is ${post.translation}, and there is none`)
    if (other.lang === post.lang)
      throw new Error(`blog: ${post.slug} and its translation ${other.slug} are both ${post.lang}`)
    if (other.translation !== post.slug)
      throw new Error(`blog: ${other.slug} does not name ${post.slug} as its translation`)
  }
  return posts
}

/** Every post's front matter, for what is built from all of them at once. */
export const readPosts = (): PostMeta[] =>
  checkTranslations(
    checkUnique(
      readdirSync(DIR, { recursive: true, encoding: 'utf8' })
        .filter(file => file.endsWith('.mdx'))
        .map(file => parsePost(file, readFileSync(DIR + file, 'utf8')))
    )
  )

// The languages a code block is coloured in, by the name a fence gives them,
// and the name a reader knows them by.
const LANGUAGES: Record<string, string> = {
  ts: 'TypeScript',
  tsx: 'TSX',
  js: 'JavaScript',
  jsx: 'JSX',
  yaml: 'YAML',
  sh: 'Shell',
  json: 'JSON',
  md: 'Markdown',
  php: 'PHP',
  kotlin: 'Kotlin',
  java: 'Java',
  hcl: 'HCL',
  css: 'CSS',
  gherkin: 'Gherkin',
  makefile: 'Makefile',
}

type Node = {
  type: string
  tagName?: string
  value?: string
  properties?: Record<string, unknown>
  children?: Node[]
}

/**
 * Numbers a post's code blocks, in the order they come. Each is named for a
 * screen reader (src/features/blog/components.tsx), and two blocks of one
 * language would otherwise share a name.
 */
export const rehypeNumberCode = () => (tree: Node) => {
  let n = 0
  const walk = (node: Node) => {
    if (node.tagName === 'pre') node.properties = { ...node.properties, dataBlock: ++n }
    node.children?.forEach(walk)
  }
  walk(tree)
}

const text = (node: Node): string => node.value ?? (node.children ?? []).map(text).join('')

/**
 * Drops a table's header row when every cell of it is empty. GFM has no table
 * without one, so `|  |  |` over the delimiter row is how a post asks for a
 * table of rows only — and gets no empty header for a screen reader to read.
 */
export const rehypeHeadlessTables = () => (tree: Node) => {
  const walk = (node: Node) => {
    if (node.tagName === 'table')
      node.children = node.children?.filter(c => c.tagName !== 'thead' || text(c).trim())
    node.children?.forEach(walk)
  }
  walk(tree)
}

/**
 * Gives a heading the short anchor written after it: `## A long title [#short]`
 * becomes `/blog/<slug>#short`, and the heading a link to it, to copy. Written
 * by hand, so rewording a title breaks nobody's link. Two of one name in a post
 * stop the build.
 */
export const rehypeHeadingAnchors = () => (tree: Node) => {
  const seen = new Set<string>()
  for (const node of tree.children ?? []) {
    const last = node.children?.at(-1)
    if (!/^h[2-6]$/.test(node.tagName ?? '') || !last?.value) continue
    const [mark, id] = /\s*\[#([a-z0-9-]+)\]$/.exec(last.value) ?? []
    if (!mark || !id) continue
    if (seen.has(id)) throw new Error(`blog: two headings are named #${id}`)
    seen.add(id)
    last.value = last.value.slice(0, -mark.length)
    node.properties = { ...node.properties, id }
    node.children = [
      {
        type: 'element',
        tagName: 'a',
        properties: { href: `#${id}` },
        children: node.children,
      },
    ]
  }
}

/**
 * Gives a post's own pictures (`![alt](/assets/blog/…)`) their size and a blur
 * to show until they load (src/features/blog/picture.tsx).
 */
export const rehypePictureHints = () => async (tree: Node) => {
  const walk = async (node: Node): Promise<void> => {
    if (node.tagName === 'img')
      node.properties = {
        ...node.properties,
        ...(await pictureHint(String(node.properties?.src))),
      }
    await Promise.all((node.children ?? []).map(walk))
  }
  await walk(tree)
}

// Their text is read as it is written, not set as prose.
const VERBATIM = new Set(['pre', 'code', 'kbd', 'script', 'style'])

/**
 * Keeps a number with its unit, and a Czech one-letter word with the next word
 * (nbsp), so nobody types &nbsp;. Only text nodes change: a component's props
 * and an expression keep what the post wrote.
 */
export const rehypeNbsp = () => (tree: Node, file: { value: unknown }) => {
  const front = FRONT_MATTER.exec(String(file.value))?.[1] ?? ''
  const lang = /^lang:\s*(\w+)\s*$/m.exec(front)?.[1] ?? 'en'
  const walk = (node: Node) => {
    if (node.type === 'text' && node.value) node.value = nbsp(node.value, lang)
    else if (!VERBATIM.has(node.tagName ?? '')) node.children?.forEach(walk)
  }
  walk(tree)
}

export function blogPlugin(): Plugin[] {
  const compiler = mdx({
    include: /\/content\/blog\/\d{4}\/[^/]+\.mdx$/,
    // The front matter is recognised, so it is left out of the body (parsePost
    // reads it). GFM adds tables, strikethrough, task lists and footnotes.
    remarkPlugins: [remarkFrontmatter, remarkGfm],
    // A picture alone in its paragraph comes out of it, so it can be a figure
    // with its caption (src/features/blog/components.tsx).
    // A code block is coloured here, at build time, so the page carries spans
    // and no highlighter reaches the browser. Both themes go in as CSS
    // variables, and blog.css picks one the way tokens.css picks the page's.
    // The "-default" GitHub themes, since their every colour reaches 4.5:1 on
    // the page's backgrounds (WCAG 1.4.3), which the classic ones' comments do
    // not. Only these languages load; a fence in another stays plain text
    // until it is added here.
    rehypePlugins: [
      rehypeUnwrapImages,
      [
        rehypeShiki,
        {
          themes: { light: 'github-light-default', dark: 'github-dark-default' },
          defaultColor: false,
          langs: Object.keys(LANGUAGES) as RehypeShikiOptions['langs'],
          // The language's name goes with the block, for its label.
          transformers: [
            {
              pre(node) {
                node.properties['data-language'] = LANGUAGES[this.options.lang] ?? this.options.lang
              },
            },
          ],
        } satisfies RehypeShikiOptions,
      ],
      rehypeNumberCode,
      rehypeHeadlessTables,
      rehypeHeadingAnchors,
      rehypeNbsp,
      rehypePictureHints,
    ],
    // The footnotes' heading is the site's word, whatever the post's language.
    remarkRehypeOptions: { footnoteLabelProperties: { className: ['sr-only'], lang: 'en' } },
  })
  // Its transform is a plain function of the file, and its result, source map
  // included, is what Vite takes.
  const compile = compiler.transform as (code: string, id: string) => Promise<{ code: string }>

  const body: Plugin = {
    name: 'blog:mdx',
    enforce: 'pre',
    // @mdx-js/rollup drops the query before matching, so it would compile
    // `?meta` too. A post's own file only.
    transform(code, id) {
      if (!id.includes('?')) return compile(code, id)
    },
  }
  const meta: Plugin = {
    name: 'blog:meta',
    // Every post at once, so two of one name stop the build before anything
    // is built from either.
    buildStart() {
      readPosts()
    },
    load(id) {
      const match = /\/content\/blog\/(\d{4}\/[^/]+\.mdx)\?meta$/.exec(id)
      if (!match) return
      const front = parsePost(match[1], readFileSync(id.split('?')[0], 'utf8'))
      return `export default ${JSON.stringify(front)}`
    },
  }
  return [body, meta]
}
