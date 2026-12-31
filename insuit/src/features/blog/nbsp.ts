// The space between a number's groups of three. "5 123 people" is read as 5123.
const THOUSANDS_SPACE = /(?<=(?<![\d.,])\d{1,3}(?:\s\d{3})*)[^\S\u00A0]+(?=\d{3}(?!\d))/g

// The space before a unit. The words are open at the end on purpose, for their
// endings (milionů, metrů); one missing here only means its number may end a line.
const UNIT_SPACE =
  /(?<=\d)[^\S\u00A0]+(?=[%‰°€$£]|(?:Kč|korun|crown|eur(?!op)|doll?ar|tisíc|thousand|mill?i[oó]n|miliard|billion|tonne|metr(?!i)|hodin|hour|minut)|(?:tun[ay]?|met(?:er|re)s?|[kcm]?m|[km]?g|t|px|[kMGT]?B|[kM]?W|[kM]?Wh)[²³]?(?![\p{L}\d]))/gu

/**
 * A number holds on to its unit (59 %, 200 Kč, 9 million) and its groups of
 * three to each other (3 432): the space between them becomes a no-break one.
 */
const numbers = (text: string) =>
  text.replace(THOUSANDS_SPACE, '\u00A0').replace(UNIT_SPACE, '\u00A0')

/**
 * The no-break spaces of a text in its language. Czech typesetting also keeps a
 * one-letter preposition or conjunction (v, k, s, z, o, u, a, i) off the end of
 * a line, also in a run like "a v lese".
 */
export const nbsp = (text: string, lang: string) =>
  lang === 'cs'
    ? numbers(text).replace(/(?<=^|[\s([„“"»'])([KkSsVvZzOoUuAaIi])[^\S\u00A0]+/g, '$1\u00A0')
    : numbers(text)

/** A post's title as a page shows it; <title> and link previews keep it as written. */
export const shownTitle = (post: { title: string; lang: string }) => nbsp(post.title, post.lang)

/**
 * A title's sentences, so a page can break between them. A dot ends one only
 * after a word of five letters or more, so "31. prosince", "s. r. o." and "např."
 * hold; an end it misses only means the title wraps as any other.
 */
export const sentences = (text: string) =>
  text.split(/(?<=(?:[?!…]|\p{L}{5,}\.)[“”"'’»)\]]*) (?=[„“"'‚«([]*\p{Lu})/u)
