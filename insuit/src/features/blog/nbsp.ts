/**
 * Czech typesetting keeps a one-letter preposition or conjunction (v, k, s, z,
 * o, u, a, i) off the end of a line: the space after it becomes a no-break
 * one, also in a run like "a v lese". A number holds on to its unit (59 %,
 * 200 Kč, 9 milionů) and its groups of three to each other (3 432).
 */
export const nbsp = (text: string) =>
  text
    .replace(/(?<=^|[\s([„“"»'])([KkSsVvZzOoUuAaIi])[^\S\u00A0]+/g, '$1\u00A0')
    .replace(/(?<=(?<![\d.,])\d{1,3}(?:\s\d{3})*)[^\S\u00A0]+(?=\d{3}(?!\d))/g, '\u00A0')
    .replace(UNIT_SPACE, '\u00A0')

// A unit missing here only means its number may end a line.
const UNIT_SPACE =
  /(?<=\d)[^\S\u00A0]+(?=[%‰°€$£]|(?:Kč|eur|dolar|tisíc|mili[oó]n|miliard|tun|metr)|(?:[kcm]?m|[km]?g|t|px|[kMGT]?B|[kM]?W|[kM]?Wh)[²³]?(?![\p{L}\d]))/gu

/** A post's title as a page shows it; <title> and link previews keep it as written. */
export const shownTitle = (post: { title: string; lang: string }) =>
  post.lang === 'cs' ? nbsp(post.title) : post.title

/**
 * A title's sentences, so a page can break between them. A dot ends one only
 * after a word of five letters or more, so "31. prosince", "s. r. o." and "např."
 * hold; an end it misses only means the title wraps as any other.
 */
export const sentences = (text: string) =>
  text.split(/(?<=(?:[?!…]|\p{L}{5,}\.)[“”"'’»)\]]*) (?=[„“"'‚«([]*\p{Lu})/u)
