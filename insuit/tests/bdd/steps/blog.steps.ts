// The blog's posts and what a post can carry: video, code, tables, links out.
import { Given, When, Then } from '@cucumber/cucumber'
import { expect } from '@playwright/test'
import { ROUTES } from '@/app/routes'
import { AppWorld } from '@tests/bdd/support/world'

Given('I open the blog with {string}', async function (this: AppWorld, query: string) {
  await this.page.goto(`${ROUTES.blog}${query}`)
})

Given('I open the post {string}', async function (this: AppWorld, slug: string) {
  await this.page.goto(`${ROUTES.blog}/${slug}`)
})

Then('I am offered a button to play the video', async function (this: AppWorld) {
  await expect(
    this.page.getByRole('button', { name: /^Play the video: Rick Astley/ })
  ).toBeVisible()
})

Then('I am offered a button to show the Instagram post', async function (this: AppWorld) {
  await expect(this.page.getByRole('button', { name: /^Show the Instagram post: / })).toBeVisible()
})

Then('I see a postscript from {string}', async function (this: AppWorld, day: string) {
  await expect(this.page.getByRole('region', { name: 'Postscript' })).toContainText(day)
})

Then(
  'the video {string} is taller than it is wide',
  async function (this: AppWorld, title: string) {
    const box = await this.page
      .getByRole('button', { name: `Play the video: ${title}` })
      .boundingBox()
    expect(box?.height).toBeGreaterThan(box?.width ?? Infinity)
  }
)

When('I point at the video', async function (this: AppWorld) {
  await this.page.getByRole('button', { name: /^Play the video: Rick Astley/ }).hover()
})

Then("the code's keywords stand out from the rest of it", async function (this: AppWorld) {
  const block = this.page.getByRole('group', { name: 'Code' }).first()
  const keyword = block.getByText('export', { exact: true })
  const plain = await block.evaluate(el => getComputedStyle(el).color)
  await expect(keyword).not.toHaveCSS('color', plain)
})

Then('I see a table with a header row', async function (this: AppWorld) {
  await expect(
    this.page.getByRole('table').filter({ has: this.page.getByRole('columnheader') })
  ).not.toHaveCount(0)
})

Then('I see a table without one', async function (this: AppWorld) {
  await expect(
    this.page.getByRole('table').filter({ hasNot: this.page.getByRole('columnheader') })
  ).not.toHaveCount(0)
})

Then('the link {string} opens in a new tab', async function (this: AppWorld, name: string) {
  const link = this.page.getByRole('link', { name: `${name} (opens in a new tab)` })
  await expect(link).toHaveAttribute('target', '_blank')
})

Then(
  'a link to it is shared with the picture {string}',
  async function (this: AppWorld, alt: string) {
    await expect(this.page.locator('meta[property="og:image:alt"]')).toHaveAttribute(
      'content',
      new RegExp(alt)
    )
  }
)

Then('search engines are told its address here is the original', async function (this: AppWorld) {
  // The build's own site may not be this server: the path is what counts.
  const { pathname } = new URL(this.page.url())
  await expect(this.page.locator('link[rel="canonical"]')).toHaveAttribute(
    'href',
    new RegExp(`^https?://[^/]+${pathname}$`)
  )
})

Given('today is {string}', async function (this: AppWorld, day: string) {
  await this.page.clock.setFixedTime(new Date(`${day}T12:00:00`))
})

Then('I read that it was {string}', async function (this: AppWorld, text: string) {
  await expect(this.page.getByText(text)).toBeVisible()
})

Then(
  'the post {string} is marked {string}',
  async function (this: AppWorld, title: string, mark: string) {
    const post = this.page.getByRole('main').getByRole('listitem').filter({ hasText: title })
    await expect(post).toContainText(`${title} ${mark}`)
  }
)

Then(
  '{string} and {string} in the {word} never part at the end of a line',
  async function (this: AppWorld, word: string, next: string, part: string) {
    const where = { title: 'h1', text: '.content' }[part]
    if (!where) throw new Error(`no part of a post is called "${part}"; title or text`)
    // A no-break space holds them, read raw: toContainText would count it as a space.
    const text = await this.page.getByRole('article').locator(where).textContent()
    expect(text).toContain(`${word}\u00A0${next}`)
  }
)

Given('I open the Czech post {string}', async function (this: AppWorld, slug: string) {
  await this.page.goto(`/cs${ROUTES.blog}/${slug}`)
})

When('I open the letter {string}', async function (this: AppWorld, name: string) {
  await this.page.getByRole('button', { name }).click()
})

Then('I see the letter captioned {string}', async function (this: AppWorld, caption: string) {
  await expect(this.page.getByRole('dialog', { name: 'Fotka' }).locator('figcaption')).toHaveText(
    new RegExp(caption)
  )
})

Given("the post's picture {string} never arrives", async function (this: AppWorld, name: string) {
  await this.page.route(`**/${name}`, route => route.abort())
})

Then('a blur of the picture holds its place', async function (this: AppWorld) {
  const place = this.page.locator('.blog-picture')
  await expect(place).toHaveCSS('background-image', /^url\("data:image/)
  expect((await place.boundingBox())!.height).toBeGreaterThan(100)
})
