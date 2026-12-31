import { AxeBuilder } from '@axe-core/playwright'
import { test, expect } from '@tests/e2e/fixture'
import { CZECH_LIST, CZECH_POST, expectCleanTakeover, waitForApp } from '@tests/e2e/takeover'
import { BLOG_ROUTES, ROUTES } from '@/app/routes'
import { NARROW_PHONE, WIDE } from '@tests/viewports'

declare global {
  interface Window {
    /** Whether a post was ever on the page without its text. */
    openedEmpty?: boolean
  }
}

// hello.mdx stays for these tests. It is hidden: in no list and no sitemap,
// found by its address only.
const HELLO = `${ROUTES.blog}/hello`

// hello.mdx's pictures are remote stock photos, and the fixture refuses the
// network: each is answered with a tall picture drawn here, so a test still has
// a picture to lay out, the viewer's fit to the screen included.
const TALL_PICTURE =
  '<svg xmlns="http://www.w3.org/2000/svg" width="1000" height="1500"><rect width="100%" height="100%" fill="#888"/></svg>'
test.beforeEach(async ({ page }) => {
  await page.route(
    url => url.hostname === 'picsum.photos',
    route => route.fulfill({ body: TALL_PICTURE, contentType: 'image/svg+xml' })
  )
})

test("the home page's menu leads to the blog and back, in one row on a phone", async ({ page }) => {
  await page.setViewportSize(NARROW_PHONE)
  await page.goto(ROUTES.home)
  const links = page.getByRole('contentinfo').getByRole('link')
  const tops = await links.evaluateAll(all => all.map(a => a.getBoundingClientRect().top))
  expect(new Set(tops).size).toBe(1)

  await links.filter({ hasText: 'Blog' }).click()
  await expect(page).toHaveURL(ROUTES.blog)
  await expect(page.getByRole('heading', { name: 'Posts', level: 1 })).toBeVisible()
  await page.getByRole('link', { name: 'Back' }).click()
  await expect(page).toHaveURL(ROUTES.home)
})

test("the blog's and the CV's styles each load on their own pages only", async ({ page }) => {
  const styles = (name: string) => page.locator(`link[rel="stylesheet"][href*="/${name}-"]`)
  for (const [path, blog, cv] of [
    [ROUTES.home, 0, 0],
    [ROUTES.blog, 1, 0],
    [`${ROUTES.blog}/hello`, 1, 0],
    [ROUTES.cv, 0, 1],
  ] as const) {
    await page.goto(path)
    await expect(styles('blog'), path).toHaveCount(blog)
    await expect(styles('cv'), path).toHaveCount(cv)
  }
})

test.describe('without JavaScript', () => {
  test.use({ javaScriptEnabled: false })

  test("a post's picture has its size and its blur in the file, and shows", async ({ page }) => {
    await page.goto(LETTER_POST)
    const picture = page.locator('.blog-picture img')
    await expect(picture).toHaveAttribute('width', '1200')
    await expect(picture).toHaveCSS('opacity', '1')
    await expect(page.locator('.blog-picture')).toHaveCSS('background-image', /^url\("data:image/)
  })

  test('a hidden post is a page of its own, its text in the file', async ({ page }) => {
    await page.goto(HELLO)
    await expect(page).toHaveTitle('Hello, by Michal Landsman')
    await expect(page.getByRole('heading', { level: 1, name: 'Hello' })).toBeVisible()
    // The body is a chunk of its own; the build still writes it into the file.
    await expect(page.getByText('The blog starts here.')).toBeVisible()
    await expect(page.locator('meta[property="og:type"]')).toHaveAttribute('content', 'article')
    // Read in its own language, which its head names too.
    await expect(page.getByRole('article')).toHaveAttribute('lang', 'en')
    await expect(page.locator('meta[property="og:locale"]')).toHaveAttribute('content', 'en_US')
    await expect(page.locator('meta[property="article:published_time"]')).toHaveAttribute(
      'content',
      '2026-10-06'
    )
    // Hidden from search results as well as from the list.
    await expect(page.locator('meta[name="robots"]')).toHaveAttribute(
      'content',
      'noindex, nofollow'
    )
  })

  test('a post that does not exist is a 404', async ({ page }) => {
    const response = await page.goto(`${ROUTES.blog}/no-such-post`)
    expect(response?.status()).toBe(404)
  })
})

// Coloured at build time (vite/blog.ts), so the colours are in the page; the
// theme picks which, the OS first and the toggle over it.
test('code is coloured by its language, in the theme the page is in', async ({ page }) => {
  await page.goto(HELLO)
  const keyword = page
    .getByRole('group', { name: 'Code' })
    .first()
    .getByText('export', { exact: true })
  const color = () => keyword.evaluate(el => getComputedStyle(el).color)

  await page.emulateMedia({ colorScheme: 'light' })
  const light = await color()
  await page.emulateMedia({ colorScheme: 'dark' })
  const dark = await color()
  expect(light).not.toBe(dark)

  await page.evaluate(() => (document.documentElement.dataset.theme = 'light'))
  expect(await color()).toBe(light)
  await page.emulateMedia({ colorScheme: 'light' })
  await page.evaluate(() => (document.documentElement.dataset.theme = 'dark'))
  expect(await color()).toBe(dark)

  // Paper is white whatever the screen is, so it gets the light colours.
  await page.emulateMedia({ media: 'print', colorScheme: 'dark' })
  expect(await color()).toBe(light)
})

test("a table's rows alternate and light up under the pointer, its header is optional", async ({
  page,
}) => {
  await page.goto(HELLO)
  const [withHead, rowsOnly] = [0, 1].map(i => page.getByRole('table').nth(i))
  await expect(withHead.getByRole('columnheader')).toHaveCount(3)
  // An empty header row in the markdown is no header at all, not an empty one.
  await expect(rowsOnly.getByRole('columnheader')).toHaveCount(0)
  await expect(rowsOnly.getByRole('row').first()).toContainText('Light theme')

  const rows = rowsOnly.getByRole('row')
  const background = (i: number) => rows.nth(i).evaluate(el => getComputedStyle(el).backgroundColor)
  const [odd, even] = [await background(0), await background(1)]
  expect(odd).not.toBe(even)
  await rows.nth(0).hover()
  expect(await background(0)).not.toBe(odd)
  expect(await background(0)).not.toBe(even)
})

test("a link in a post opens a new tab and says so, a footnote's mark does not", async ({
  page,
}) => {
  await page.goto(HELLO)
  const out = page.getByRole('link', { name: 'link out (opens in a new tab)' })
  await expect(out).toHaveAttribute('target', '_blank')
  await expect(out).toHaveAttribute('rel', 'noopener')
  await expect(
    page.getByRole('link', { name: 'link within the site (opens in a new tab)' })
  ).toHaveAttribute('target', '_blank')
  const mark = page.locator('a[data-footnote-ref]')
  await expect(mark).not.toHaveAttribute('target', /./)
  await mark.click()
  await expect(page).toHaveURL(/#user-content-fn-1$/)
})

test('text copied from a post leaves out the words meant for a screen reader', async ({ page }) => {
  await page.goto(HELLO)
  const link = page.getByRole('link', { name: 'link out (opens in a new tab)' })
  const copied = await link.evaluate(el => {
    getSelection()!.selectAllChildren(el.closest('p')!)
    return getSelection()!.toString()
  })
  expect(copied).toContain('link out')
  expect(copied).not.toContain('opens in a new tab')
})

test('React takes a post over without an error, and back to the list', async ({ page }) => {
  await expectCleanTakeover(page, HELLO)

  // Back is one level up, to the list, not home.
  await page.getByRole('link', { name: 'Back', exact: true }).click()
  await expect(page).toHaveURL(ROUTES.blog)
  await expect(page.getByRole('heading', { name: 'Posts' })).toBeVisible()
})

test('the list shows the posts, but not a hidden one', async ({ page }) => {
  await page.goto(ROUTES.blog)
  await expect(page.getByRole('heading', { level: 1, name: 'Posts' })).toBeVisible()
  await expect(page.getByRole('main').getByRole('link', { name: 'Hello' })).toHaveCount(0)
})

test('the English list leaves out the Czech posts, the Czech one marks the English, right after the title', async ({
  page,
}) => {
  await page.setViewportSize(NARROW_PHONE)
  await expectCleanTakeover(page, ROUTES.blog)
  const items = page.getByRole('main').getByRole('listitem')
  await expect(items.filter({ hasText: 'Ban fireworks' })).not.toContainText('English')
  await expect(items.filter({ hasText: 'Nevybírejte peníze' })).toHaveCount(0)

  // A hidden post, so it stays English only when every published one has a translation.
  await expectCleanTakeover(page, `${BLOG_ROUTES.cs}?qa=true`)
  await expect(items.filter({ hasText: 'Only in English' })).toContainText(
    'kept for the tests angličtina'
  )
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(NARROW_PHONE.width)
})

test("each list's footer leads to the other, named in the language it leads to", async ({
  page,
}) => {
  await page.goto(ROUTES.blog)
  await waitForApp(page)
  await page.getByRole('contentinfo').getByRole('link', { name: 'Číst česky' }).click()
  await expect(page).toHaveURL(BLOG_ROUTES.cs)
  await expect(page.getByRole('heading', { level: 1, name: 'Články' })).toBeVisible()
  await page.getByRole('contentinfo').getByRole('link', { name: 'Read in English' }).click()
  await expect(page).toHaveURL(ROUTES.blog)
  await expect(page.getByRole('heading', { level: 1, name: 'Posts' })).toBeVisible()

  await page.goto(HELLO)
  await expect(page.getByRole('contentinfo').getByRole('link', { name: 'Číst česky' })).toHaveCount(
    0
  )
})

test('the switch keeps ?qa=true, so the other list shows its hidden posts too', async ({
  page,
}) => {
  await page.goto(`${ROUTES.blog}?qa=true`)
  await waitForApp(page)
  await page.getByRole('contentinfo').getByRole('link', { name: 'Číst česky' }).click()
  await expect(page).toHaveURL(`${BLOG_ROUTES.cs}?qa=true`)
  await expect(page.getByRole('main').getByRole('link', { name: 'Ahoj' })).toBeVisible()
})

test('with ?qa=true the list shows the hidden posts too, marked', async ({ page }) => {
  await expectCleanTakeover(page, `${ROUTES.blog}?qa=true`)
  const hello = page.getByRole('main').getByRole('listitem').filter({ hasText: 'Hello' })
  await expect(hello.getByRole('link', { name: 'Hello' })).toHaveAttribute('href', HELLO)
  await expect(hello.locator('time')).toHaveAttribute('datetime', '2026-10-06')
  await expect(hello).toContainText('hidden')

  await hello.getByRole('link', { name: 'Hello' }).click()
  await expect(page.getByRole('heading', { level: 1, name: 'Hello' })).toBeVisible()
})

test('Hello opens by its address, its body loaded in the browser', async ({ page }) => {
  await page.goto(ROUTES.blog)
  // So the next address is a navigation in the app, which loads the post's own
  // chunk, rather than a page load that brings it in the file.
  await waitForApp(page)
  await page.evaluate(path => {
    history.pushState({}, '', path)
    dispatchEvent(new PopStateEvent('popstate'))
  }, HELLO)

  await expect(page).toHaveTitle('Hello, by Michal Landsman')
  await expect(page.getByRole('heading', { level: 1, name: 'Hello' })).toBeVisible()
  await expect(page.getByText('The blog starts here.')).toBeVisible()
})

test('the video in Hello plays on a click, and loads nothing before it', async ({ page }) => {
  // What the page asks YouTube for; the thumbnail is the site's own file.
  const youtube: string[] = []
  page.on('request', request => {
    if (/youtube|ytimg/.test(new URL(request.url()).hostname)) youtube.push(request.url())
  })
  await page.goto(HELLO)
  await waitForApp(page)

  const play = page.getByRole('button', {
    name: 'Play the video: Rick Astley: Never Gonna Give You Up',
  })
  await expect(play).toBeVisible()
  // Its thumbnail, served by the site.
  await expect(play.locator('img')).toHaveJSProperty('complete', true)
  expect(await play.locator('img').evaluate((img: HTMLImageElement) => img.naturalWidth)).toBe(1280)
  await expect(page.locator('iframe')).toHaveCount(0)
  expect(youtube).toEqual([])

  await play.click()
  const player = page.getByTitle('Rick Astley: Never Gonna Give You Up')
  await expect(player).toHaveAttribute(
    'src',
    'https://www.youtube-nocookie.com/embed/DLzxrzFCyOs?autoplay=1'
  )
  // Asked to play straight away, and allowed to.
  await expect(player).toHaveAttribute('allow', /autoplay/)
  await expect.poll(() => youtube[0]).toContain('youtube-nocookie.com/embed/DLzxrzFCyOs')
})

test('the day a post was updated is said shortly, the whole date on hover', async ({ page }) => {
  await page.setViewportSize(NARROW_PHONE)
  const updated = page.locator('time[datetime="2026-11-02"]')
  for (const [now, text] of [
    ['2026-11-02T12:00:00', 'updated today'],
    ['2026-12-31T12:00:00', 'updated November 2'],
    ['2027-01-01T12:00:00', 'updated November 2, 2026'],
  ]) {
    await page.clock.setFixedTime(new Date(now))
    await expectCleanTakeover(page, HELLO)
    await expect(updated).toHaveText(new RegExp(`^${text}( \\(November 2, 2026\\))?$`))
  }
  await page.clock.setFixedTime(new Date('2026-11-02T12:00:00'))
  await page.goto(HELLO)
  await waitForApp(page)
  await updated.hover()
  await expect(updated).toHaveAttribute('data-tooltip', 'November 2, 2026')
  await expect.poll(() => updated.evaluate(el => getComputedStyle(el, '::after').opacity)).toBe('1')
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(NARROW_PHONE.width)
})

test('a Czech post has the whole page in Czech, in the file and after a link', async ({ page }) => {
  const expectCzech = async () => {
    await expect(page.locator('html')).toHaveAttribute('lang', 'cs')
    await expect(page.getByRole('link', { name: 'Zpět' })).toBeVisible()
    await expect(page.getByText('19. července 2023')).toBeVisible()
    await expect(page.getByRole('button', { name: /^Přepnout na .* vzhled$/ })).toBeVisible()
    await expect(page).toHaveTitle('Nevybírejte peníze z bankomatu, Michal Landsman')
  }
  await page.goto(CZECH_POST)
  await waitForApp(page)
  await expectCzech()

  // Back to the list in Czech; then from the English one into Czech by links.
  await page.getByRole('link', { name: 'Zpět' }).click()
  await expect(page).toHaveURL(BLOG_ROUTES.cs)
  await expect(page.locator('html')).toHaveAttribute('lang', 'cs')
  await expect(page.getByRole('heading', { level: 1, name: 'Články' })).toBeVisible()
  await page.goto(ROUTES.blog)
  await waitForApp(page)
  await page.getByRole('link', { name: 'Číst česky' }).click()
  await page.getByRole('link', { name: 'Nevybírejte peníze z bankomatu' }).click()
  await expect(page).toHaveURL(CZECH_POST)
  await expectCzech()

  // The browser's own buttons change the language too, past the Czech list.
  await page.goBack()
  await expect(page).toHaveURL(BLOG_ROUTES.cs)
  await page.goBack()
  await expect(page.locator('html')).toHaveAttribute('lang', 'en')
  await expect(page.getByRole('link', { name: 'Back' })).toBeVisible()
  await page.goForward()
  await page.goForward()
  await expectCzech()
})

test('the page says it is English until the Czech one it waits for is there', async ({ page }) => {
  await page.goto(ROUTES.blog)
  await waitForApp(page)
  let release = () => {}
  const held = new Promise<void>(resolve => (release = resolve))
  await page.route('**/*.js', async route => {
    await held
    await route.continue()
  })
  await page.getByRole('link', { name: 'Číst česky' }).click()
  await expect(page).toHaveURL(BLOG_ROUTES.cs)
  await expect(page.locator('html')).toHaveAttribute('lang', 'en')
  release()
  await expect(page.locator('html')).toHaveAttribute('lang', 'cs')
})

test("a post is found under its own language's address only", async ({ page }) => {
  for (const path of [CZECH_POST.replace('/cs', ''), `/cs${HELLO}`]) {
    const response = await page.goto(path)
    expect(response?.status(), path).toBe(404)
  }
  // Under /cs/ the page that says so is Czech.
  await expect(page.getByRole('heading', { name: 'Tady nic není' })).toBeVisible()
})

test('the Instagram post in Hello loads on a click, and nothing before it', async ({ page }) => {
  await page.setViewportSize(NARROW_PHONE)
  const instagram: string[] = []
  page.on('request', request => {
    if (/instagram/.test(new URL(request.url()).hostname)) instagram.push(request.url())
  })
  await page.goto(HELLO)
  await waitForApp(page)
  const show = page.getByRole('button', { name: /^Show the Instagram post: / })
  await expect(show).toContainText('Bleeding me dry')
  // Its title, two lines on a phone, stays clear of the play badge.
  const box = (selector: string) =>
    show.locator(selector).evaluate(el => el.getBoundingClientRect())
  expect((await box('.video-badge')).bottom).toBeLessThanOrEqual(
    (await box('.blog-video-title')).top
  )
  expect(instagram).toEqual([])

  await show.click()
  const post = page.getByTitle(/^Bleeding me dry/)
  await expect(post).toBeFocused()
  await expect(post).toHaveAttribute('src', 'https://www.instagram.com/p/CtHygKUohK1/embed/')
  // It does not push the page sideways on a phone.
  expect(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth)).toBe(0)
})

test('a gallery in Hello opens a picture full size, and the arrows step through', async ({
  page,
}) => {
  await page.goto(HELLO)
  await waitForApp(page)

  await page.getByRole('button', { name: /A pug wrapped up/ }).click()
  const photo = page.getByRole('dialog', { name: 'Photo' })
  await expect(photo).toBeVisible()
  // A caption of its own wins over the alt text.
  await expect(photo.locator('figcaption')).toHaveText(/Ready for autumn/)

  await page.keyboard.press('ArrowRight')
  await expect(photo.locator('figcaption')).toHaveText(/Christian Joudrey/)
  await page.keyboard.press('Escape')
  await expect(photo).toBeHidden()
})

test('a swipe in the viewer steps through the gallery, as the arrows do', async ({ page }) => {
  await page.goto(HELLO)
  await waitForApp(page)

  await page.getByRole('button', { name: /A pug wrapped up/ }).click()
  const photo = page.getByRole('dialog', { name: 'Photo' })
  const swipe = async (from: number, to: number) => {
    const figure = photo.locator('figure')
    await figure.dispatchEvent('touchstart', {
      touches: [{ identifier: 0, clientX: from, clientY: 300 }],
    })
    await figure.dispatchEvent('touchend', {
      touches: [],
      changedTouches: [{ identifier: 0, clientX: to, clientY: 300 }],
    })
  }

  await swipe(400, 200)
  await expect(photo.locator('figcaption')).toHaveText(/Christian Joudrey/)
  await swipe(200, 400)
  await expect(photo.locator('figcaption')).toHaveText(/Ready for autumn/)
  // A tap is not a swipe: a short move leaves the photo where it is.
  await swipe(400, 380)
  await expect(photo.locator('figcaption')).toHaveText(/Ready for autumn/)
})

// The one post with <AnnotatedLetter>, which it imports itself.
const LETTER_POST = '/cs/blog/ceska-komora-zivnostniku'

test('a post opens from the list whole, its title in place from the start', async ({ page }) => {
  await page.goto(CZECH_LIST)
  await waitForApp(page)
  // A stylesheet that comes late must not hold the text back.
  await page.route(/\.css$/, async route => {
    await new Promise(resolve => setTimeout(resolve, 500))
    await route.fallback()
  })
  await page.evaluate(() => {
    window.openedEmpty = false
    new MutationObserver(() => {
      const content = document.querySelector('.blog-post .content')
      if (content && !content.textContent) window.openedEmpty = true
    }).observe(document.body, { childList: true, subtree: true })
  })
  await page.locator(`a[href="${LETTER_POST}"]`).click()
  await expect(page.locator('.annotated-letter')).toBeVisible()
  expect(await page.evaluate(() => window.openedEmpty)).toBe(false)
})

test("a post's picture holds its place as a blur, then fades in over it", async ({ page }) => {
  let arrive = () => {}
  const held = new Promise<void>(resolve => (arrive = resolve))
  await page.route('**/ceska-komora-zivnostniku.jpg', async route => {
    await held
    await route.fallback()
  })
  await page.goto(CZECH_LIST)
  await waitForApp(page)
  await page.locator(`a[href="${LETTER_POST}"]`).click()
  const picture = page.locator('.blog-picture img')
  await expect(picture).toHaveCSS('opacity', '0')
  await expect(page.locator('.blog-picture')).toHaveCSS('background-image', /^url\("data:image/)
  const before = await picture.boundingBox()
  expect(before!.width / before!.height).toBeCloseTo(1200 / 630, 1)

  arrive()
  await expect(picture).toHaveCSS('opacity', '1')
  expect(await picture.boundingBox()).toEqual(before)
})

test('a letter stands beside its list on a wide screen, above it on a narrow one', async ({
  page,
}) => {
  await page.goto(LETTER_POST)
  await waitForApp(page)
  const picture = page.getByRole('button', { name: /Přepis dopisu/ })
  const first = page.locator('.annotated-letter li').first()
  const boxes = async () => {
    const [a, b] = [await picture.boundingBox(), await first.boundingBox()]
    if (!a || !b) throw new Error('not laid out')
    return { a, b }
  }

  for (const width of [1200, WIDE.width]) {
    await page.setViewportSize({ width, height: 800 })
    const { a, b } = await boxes()
    expect(b.x).toBeGreaterThan(a.x + a.width)
    expect(b.y).toBeLessThan(a.y + a.height)
    expect(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth)).toBe(0)
  }

  // Opened, it is taller than the screen and starts at its top.
  const viewer = page.getByRole('dialog', { name: 'Fotka' })
  await picture.click()
  await expect.poll(() => viewer.evaluate(el => el.scrollHeight > el.clientHeight)).toBe(true)
  expect(await viewer.evaluate(el => el.scrollTop)).toBe(0)
  await page.keyboard.press('Escape')
  await expect(viewer).toBeHidden()

  await page.setViewportSize(NARROW_PHONE)
  const { a, b } = await boxes()
  expect(b.y).toBeGreaterThan(a.y + a.height)

  // On a phone it is wider than the screen and scrolls, so its text can be read.
  await picture.click()
  await expect(viewer).toBeVisible()
  expect(await viewer.evaluate(el => el.scrollWidth > el.clientWidth)).toBe(true)
  await page.keyboard.press('Escape')
  await expect(viewer).toBeHidden()
})

test('a letter keeps its place on the page before its picture arrives', async ({ page }) => {
  await page.route('**/*-dopis.webp', route => route.abort())
  await page.setViewportSize(WIDE)
  await page.goto(LETTER_POST)
  const box = await page.locator('.annotated-letter .photo-zoom img').boundingBox()
  expect(box?.height).toBeGreaterThan(box?.width ?? Infinity)
})

test('a title of two sentences breaks between them', async ({ page }) => {
  await page.setViewportSize(WIDE)
  await page.goto(LETTER_POST)
  const [first, second] = await page
    .locator('h1 > span')
    .evaluateAll(all => all.map(el => el.getBoundingClientRect()))
  // Each on one line: the first is no taller than the short second one.
  expect(first.height).toBe(second.height)
  expect(second.top).toBeGreaterThanOrEqual(first.bottom)
})

test('a post fits a 320 px screen: a long address wraps, wide parts scroll in place', async ({
  page,
}) => {
  await page.setViewportSize(NARROW_PHONE)
  await page.goto(HELLO)
  // WCAG 1.4.10: nothing pushes the page sideways.
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320)
})

test('a tall picture in the viewer fits the screen, its close button on it', async ({ page }) => {
  await page.setViewportSize(WIDE)
  await page.goto(HELLO)
  await waitForApp(page)
  await page.getByRole('button', { name: /A pug wrapped up/ }).click()
  const photo = page.getByRole('dialog', { name: 'Photo' })
  await expect(photo).toBeVisible()
  await expect(photo.getByRole('button', { name: 'Close' })).toBeInViewport({ ratio: 1 })
  await expect(photo.locator('figcaption')).toBeInViewport()

  // The page behind it does not scroll while it is open.
  const before = await page.evaluate(() => scrollY)
  await page.mouse.wheel(0, 600)
  await page.waitForTimeout(200)
  expect(await page.evaluate(() => scrollY)).toBe(before)
})

test("an older video's 4:3 thumbnail is cropped to the frame, its black bars gone", async ({
  page,
}) => {
  await page.route('**/assets/blog/youtube/**', route =>
    route.fulfill({
      body: '<svg xmlns="http://www.w3.org/2000/svg" width="480" height="360"/>',
      contentType: 'image/svg+xml',
    })
  )
  await page.goto(HELLO)
  const button = page.getByRole('button', { name: /^Play the video: Rick Astley/ })
  const picture = button.locator('img')
  await expect.poll(() => picture.evaluate((img: HTMLImageElement) => img.naturalHeight)).toBe(360)
  const inside = await button.evaluate(el => el.clientHeight)
  expect(await picture.evaluate(el => el.clientHeight)).toBe(inside)
  await expect(picture).toHaveCSS('object-fit', 'cover')
})

test('a portrait video has an upright frame, whole on a phone, that play keeps', async ({
  page,
}) => {
  await page.route(/youtube-nocookie/, route => route.fulfill({ body: '' }))
  await page.setViewportSize(NARROW_PHONE)
  await page.goto(HELLO)
  await waitForApp(page)
  const button = page.getByRole('button', { name: /^Play the video: A little paws/ })
  const size = (el: Element) => ({ w: el.clientWidth, h: el.clientHeight })
  const before = await button.evaluate(size)
  expect(before.h / before.w).toBeCloseTo(16 / 9, 1)
  expect(before.h).toBeLessThan(NARROW_PHONE.height)
  await button.click()
  expect(await page.locator('iframe').evaluate(size)).toEqual(before)
})

test('pressing play hands focus to the player, named by its video', async ({ page }) => {
  await page.goto(HELLO)
  await waitForApp(page)
  await page.getByRole('button', { name: /^Play the video: Rick Astley/ }).click()
  const player = page.locator('iframe')
  await expect(player).toBeFocused()
  await expect(player).toHaveAttribute('title', 'Rick Astley: Never Gonna Give You Up')
})

test('the video says what a click does, on hover and on keyboard focus', async ({ page }) => {
  await page.goto(HELLO)
  await waitForApp(page)
  const play = page.getByRole('button', { name: /^Play the video: Rick Astley/ })
  await expect(play).toHaveAttribute('data-tooltip', 'Play video')
  const shown = () => play.evaluate(el => getComputedStyle(el, '::after').opacity)

  expect(await shown()).toBe('0')
  await play.hover()
  await expect.poll(shown).toBe('1')

  await page.mouse.move(0, 0)
  await expect.poll(shown).toBe('0')
  await play.focus()
  await page.keyboard.press('Shift+Tab')
  await page.keyboard.press('Tab')
  await expect.poll(shown).toBe('1')
})

test("a picture's title is its caption, shown under it", async ({ page }) => {
  await page.goto(HELLO)
  const figure = page.getByRole('figure').filter({ hasText: 'A fjord.' })
  await expect(figure.getByRole('img')).toBeVisible()
  await expect(figure.locator('figcaption')).toBeVisible()
})

test('Back on a post is a way out, not the page it is on', async ({ page }) => {
  await page.goto(HELLO)
  await waitForApp(page)
  await expect(page.getByRole('link', { name: 'Back', exact: true })).not.toHaveAttribute(
    'aria-current',
    /.*/
  )
})

test("a post's footnotes are titled for a screen reader only", async ({ page }) => {
  await page.goto(HELLO)
  const heading = page.getByRole('heading', { name: 'Footnotes' })
  await expect(heading).toHaveCount(1)
  expect(await heading.evaluate(el => el.getBoundingClientRect().height)).toBeLessThanOrEqual(1)
})

test('a postscript stands apart from the post, under its own day', async ({ page }) => {
  await page.goto(HELLO)
  const postscript = page.getByRole('region', { name: 'Postscript' })
  await expect(postscript).toContainText('October 20, 2026')
  await expect(postscript).toContainText('The blog has real posts now.')
})

test('a post, its video included, has no accessibility violations', async ({ page }) => {
  await page.goto(HELLO)
  await waitForApp(page)
  const { violations } = await new AxeBuilder({ page })
    .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa', 'best-practice'])
    .analyze()
  expect(violations.map(v => `${v.id}: ${v.help}`)).toEqual([])
})

test('words with a photo behind them show it small on hover and full size on a click', async ({
  page,
}) => {
  await page.goto(HELLO)
  await waitForApp(page)
  const words = page.getByRole('link', { name: 'orange with smoke' })
  const preview = words.locator('img')
  await expect(preview).toBeHidden()

  await words.hover()
  await expect(preview).toBeVisible()
  // The site's own file, fetched by the build.
  await expect(preview).toHaveJSProperty('naturalWidth', 1280)

  await words.click()
  const photo = page.getByRole('dialog', { name: 'Photo' })
  await expect(photo.locator('figcaption')).toHaveText(/Anthony Quintano, CC BY 2\.0/)
  await page.keyboard.press('Escape')
  await expect(photo).toBeHidden()
  await expect(page).toHaveURL(HELLO)
})

test('text already read turns grey, and comes back under the mouse and on the way up', async ({
  page,
}) => {
  await page.goto(HELLO)
  await waitForApp(page)
  const text = page.locator('.content > p').first()
  // How light it is, 0 to 255: a colour is `rgb(…)` or `color(srgb …)`,
  // depending on the rule it comes from.
  const colour = () =>
    text.evaluate(p => {
      const { color } = getComputedStyle(p)
      const red = Number(/[\d.]+/.exec(color)?.[0])
      return Math.round(color.startsWith('color(') ? red * 255 : red)
    })
  const unread = await colour()

  // Its last line a little under the top of the screen.
  await text.evaluate(p => scrollTo(0, p.getBoundingClientRect().bottom + scrollY - 60))
  await expect.poll(colour).not.toBe(unread)
  await page.mouse.move(0, 0)
  const box = await text.boundingBox()
  await page.mouse.move(box!.x + 20, box!.y + box!.height - 10)
  await expect.poll(colour).toBe(unread)

  await page.mouse.move(0, 0)
  await expect.poll(colour).not.toBe(unread)
  await page.evaluate(() => scrollTo(0, 0))
  await expect.poll(colour).toBe(unread)
})

test("a heading's anchor opens the post at it, and the heading links to it", async ({ page }) => {
  await page.goto(`${HELLO}#pictures`)
  const heading = page.getByRole('heading', { name: 'Pictures', exact: true })
  await expect(heading).toBeInViewport()
  await waitForApp(page)

  await page.goto(HELLO)
  await waitForApp(page)
  await heading.getByRole('link').click()
  await expect(page).toHaveURL(`${HELLO}#pictures`)
  await expect(heading).toBeInViewport()
})

// The size is declared in the page's tags (src/app/page-meta.ts), so a picture
// of another size would be laid out wrong by whoever shows the link.
test('a post with a picture of its own shows it in link previews', async ({ page }) => {
  await page.goto(`${ROUTES.blog}/ban-fireworks-for-good`)
  const content = (selector: string) => page.locator(selector).getAttribute('content')
  const { pathname } = new URL((await content('meta[property="og:image"]')) ?? '')
  expect(pathname).toBe('/assets/blog/ban-fireworks-for-good.jpg')
  expect(new URL((await content('meta[name="twitter:image"]')) ?? '').pathname).toBe(pathname)
  expect(await content('meta[property="og:image:alt"]')).toContain('Burnt-out fireworks')

  const size = await page.evaluate(async src => {
    const picture = new Image()
    picture.src = src
    await picture.decode()
    return [picture.naturalWidth, picture.naturalHeight].map(String)
  }, pathname)
  expect(size).toEqual([
    await content('meta[property="og:image:width"]'),
    await content('meta[property="og:image:height"]'),
  ])
  // Messengers leave a heavy picture out of the preview.
  const file = await (await page.request.get(pathname)).body()
  expect(file.length).toBeLessThan(300_000)
})

// The site's own underline is one box as wide as the link: under a title that
// wraps, it was a bar across the page, on the date below.
test('a title that wraps in the list is underlined line by line', async ({ page }) => {
  await page.setViewportSize(NARROW_PHONE)
  await page.goto(ROUTES.blog)
  const title = page.getByRole('link', { name: 'Ban fireworks the way we banned freons' })
  const lines = await title.evaluate(a => {
    const text = document.createRange()
    text.selectNodeContents(a)
    return text.getClientRects().length
  })
  expect(lines).toBeGreaterThan(1)
  await expect(title).toHaveCSS('text-decoration-line', 'underline')
  expect(await title.evaluate(a => getComputedStyle(a, '::after').content)).toBe('none')

  const box = (await title.boundingBox())!
  const row = page.getByRole('main').getByRole('listitem').filter({ has: title })
  const date = (await row.locator('time').boundingBox())!
  expect(date.y).toBeGreaterThan(box.y + box.height)
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true)
})

// hello.mdx and ahoj.mdx are one post in two languages, both hidden.
const AHOJ = '/cs/blog/ahoj'

test('a post and its translation link each other by an icon, named in its own language', async ({
  page,
}) => {
  await page.setViewportSize(NARROW_PHONE)
  await expectCleanTakeover(page, HELLO)
  const czech = page.getByRole('link', { name: 'Číst česky' })
  await expect(czech).toHaveAttribute('lang', 'cs')
  await expect(czech).toHaveAttribute('hreflang', 'cs')
  // An icon, so the date line stays one line on a phone, and says where on hover.
  const middle = (await czech.boundingBox())!
  const date = (await page.locator('.blog-date time').first().boundingBox())!
  expect(middle.y + middle.height / 2).toBeGreaterThan(date.y)
  expect(middle.y + middle.height / 2).toBeLessThan(date.y + date.height)
  await czech.hover()
  await expect(czech).toHaveAttribute('data-tooltip', 'Číst česky')
  await expect.poll(() => czech.evaluate(el => getComputedStyle(el, '::after').opacity)).toBe('1')
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(NARROW_PHONE.width)
  await czech.click()
  await expect(page).toHaveURL(AHOJ)
  await expect(page.locator('html')).toHaveAttribute('lang', 'cs')
  await expect(page.getByRole('heading', { level: 1, name: 'Ahoj' })).toBeVisible()

  await page.getByRole('link', { name: 'Read in English' }).click()
  await expect(page).toHaveURL(HELLO)
  await expect(page.locator('html')).toHaveAttribute('lang', 'en')
})

test.describe('with reduced motion', () => {
  test.use({ reducedMotion: 'reduce' })

  test("the translation's tooltip appears without sliding in", async ({ page }) => {
    await expectCleanTakeover(page, HELLO)
    const czech = page.getByRole('link', { name: 'Číst česky' })
    const bubble = () =>
      czech.evaluate(el => {
        const style = getComputedStyle(el, '::after')
        return [style.transform, style.transitionProperty]
      })
    expect(await bubble()).toEqual(['none', 'opacity'])
  })
})

test.describe('without JavaScript', () => {
  test.use({ javaScriptEnabled: false })

  test("a translated post's head names both languages", async ({ page }) => {
    for (const path of [HELLO, AHOJ]) {
      await page.goto(path)
      const alternates = await page
        .locator('link[rel="alternate"][hreflang]')
        .evaluateAll(links =>
          links.map(a => [a.getAttribute('hreflang'), new URL(a.getAttribute('href')!).pathname])
        )
      expect(alternates.sort(), path).toEqual([
        ['cs', AHOJ],
        ['en', HELLO],
        ['x-default', HELLO],
      ])
    }
    await expect(page.locator('meta[property="og:locale:alternate"]')).toHaveAttribute(
      'content',
      'en_US'
    )
  })

  test('a post without a translation names no other language', async ({ page }) => {
    await page.goto(CZECH_POST)
    await expect(page.locator('link[rel="alternate"][hreflang]')).toHaveCount(0)
    await expect(page.locator('meta[property="og:locale:alternate"]')).toHaveCount(0)
  })
})

test('a post and its translation are one entry in the list, in its language', async ({ page }) => {
  await expectCleanTakeover(page, `${ROUTES.blog}?qa=true`)
  const main = page.getByRole('main')
  await expect(main.getByRole('link', { name: 'Hello' })).toHaveCount(1)
  await expect(main.getByRole('link', { name: 'Ahoj' })).toHaveCount(0)
})

test('the list in Czech shows a pair in Czech', async ({ page }) => {
  await expectCleanTakeover(page, `${BLOG_ROUTES.cs}?qa=true`)
  await expect(page.locator('html')).toHaveAttribute('lang', 'cs')
  await expect(page.getByRole('heading', { level: 1, name: 'Články' })).toBeVisible()
  const items = page.getByRole('main').getByRole('listitem')
  await expect(items.filter({ hasText: 'Nevybírejte peníze' })).not.toContainText('čeština')
  await expect(items.filter({ hasText: 'Nevybírejte peníze' })).toContainText('19. července 2023')
  await expect(page.getByRole('main').getByRole('link', { name: 'Ahoj' })).toHaveCount(1)
  await expect(page.getByRole('main').getByRole('link', { name: 'Hello' })).toHaveCount(0)
})

test.describe('without JavaScript', () => {
  test.use({ javaScriptEnabled: false })

  test('each list is its own canonical page and names the other language', async ({ page }) => {
    for (const path of Object.values(BLOG_ROUTES)) {
      await page.goto(path)
      const own = await page.locator('link[rel="canonical"]').getAttribute('href')
      expect(new URL(own!).pathname, path).toBe(path)
      const alternates = await page
        .locator('link[rel="alternate"][hreflang]')
        .evaluateAll(links =>
          links.map(a => [a.getAttribute('hreflang'), new URL(a.getAttribute('href')!).pathname])
        )
      expect(alternates.sort(), path).toEqual([
        ['cs', BLOG_ROUTES.cs],
        ['en', BLOG_ROUTES.en],
        ['x-default', BLOG_ROUTES.en],
      ])
    }
  })
})

// Set at build time (vite/blog.ts, features/blog/nbsp.ts), so it is in the file.
test("a Czech post's one-letter words keep to the next word, its title's too, a number to its unit", async ({
  page,
}) => {
  await page.goto(CZECH_POST)
  // Read raw: toHaveText would count a no-break space as a space.
  const text = (selector: string) => page.getByRole('article').locator(selector).textContent()
  expect(await text('h1')).toBe('Nevybírejte peníze z\u00A0bankomatu')
  expect(await text('.content')).toContain('u\u00A0nás')
  expect(await text('.content')).toContain('200\u00A0Kč')
  await expect(page).toHaveTitle('Nevybírejte peníze z bankomatu, Michal Landsman')
})

test("a post's text breaks words at the end of a line, its headings, code and links do not", async ({
  page,
}) => {
  const hyphens = (locator: ReturnType<typeof page.locator>) =>
    locator.first().evaluate(el => getComputedStyle(el).hyphens)
  for (const path of [HELLO, CZECH_POST]) {
    await page.goto(path)
    const content = page.getByRole('article').locator('.content')
    expect(await hyphens(content.locator('> p')), path).toBe('auto')
    for (const part of ['h2', 'a'])
      expect(await hyphens(content.locator(part)), `${path} ${part}`).toBe('manual')
  }
  await page.goto(HELLO)
  const content = page.getByRole('article').locator('.content')
  for (const part of ['pre', ':not(pre) > code'])
    expect(await hyphens(content.locator(part)), part).toBe('manual')
})
