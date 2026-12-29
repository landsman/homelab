/**
 * Czech typesetting keeps a one-letter preposition or conjunction (v, k, s, z,
 * o, u, a, i) off the end of a line: the space after it becomes a no-break
 * one, also in a run like "a v lese".
 */
export const nbsp = (text: string) =>
  text.replace(/(?<=^|[\s([„“"»'])([KkSsVvZzOoUuAaIi])[^\S\u00A0]+/g, '$1\u00A0')

/** A post's title as a page shows it; <title> and link previews keep it as written. */
export const shownTitle = (post: { title: string; lang: string }) =>
  post.lang === 'cs' ? nbsp(post.title) : post.title
