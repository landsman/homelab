import { renderToStaticMarkup } from 'react-dom/server'
import { expect, test } from 'vitest'
import { dateLength, UpdatedDate } from '@/features/blog/updated-date'

test('a day is said as short as today allows', () => {
  expect(dateLength('2026-12-29', '2026-12-29')).toBe('today')
  expect(dateLength('2026-12-29', '2026-12-30')).toBe('year')
  // Three days on, but another year.
  expect(dateLength('2026-12-29', '2027-01-01')).toBe('full')
})

test('the file holds the whole date, whatever day it is built on', () => {
  const today = new Date().toISOString().slice(0, 10)
  const html = renderToStaticMarkup(<UpdatedDate day={today} />)
  expect(html).toContain(today.slice(0, 4) + '</time>')
  expect(html).not.toContain('today')
})
