import type { Page } from '@playwright/test'
import { PAGES } from '@/app/routes'
import { expect } from './fixture'

export { PAGES }

/**
 * Waits until React has taken the page over. Before that a link is a plain
 * page load and nothing reacts to a click; the theme toggle only shows once
 * the app runs, so it marks the moment.
 */
export async function waitForApp(page: Page) {
  await expect(
    page.getByRole('button', {
      name: /Switch to (dark|light) theme|Přepnout na (tmavý|světlý) vzhled/,
    })
  ).toBeVisible()
}

/**
 * Loads a page and waits for React to take it over, failing on anything the
 * browser console reports as an error on the way — which is where React says
 * that what it rendered differs from the HTML it was given.
 */
export async function expectCleanTakeover(page: Page, path: string) {
  const errors: string[] = []
  page.on('console', message => {
    if (message.type() === 'error') errors.push(message.text())
  })
  page.on('pageerror', error => errors.push(error.message))

  const response = await page.goto(path)
  await waitForApp(page)

  // The one expected line: the browser's own report of a 404 response.
  const unexpected = errors.filter(text => !(response?.status() === 404 && text.includes('404')))
  expect(unexpected).toEqual([])
}

/** The list of posts, the page around it in Czech. */
export const CZECH_LIST = '/cs/blog'

/** A post in Czech, and so the interface around it. */
export const CZECH_POST = '/cs/blog/nevybirejte-penize-z-bankomatu'

/** A post with a translation, which it links (content/blog/2026/ahoj.mdx). */
export const TRANSLATED_POST = '/cs/blog/ahoj'

/** Every page, a Czech post, a translated one, the Czech list, and an address that is none, in each language. */
export const TAKEOVER_PATHS = [
  ...PAGES,
  CZECH_POST,
  TRANSLATED_POST,
  CZECH_LIST,
  '/no-such-page',
  '/cs/no-such-page',
]
