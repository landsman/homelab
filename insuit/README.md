# insuit.cz

Personal site — a home page, what I can be hired for, a contact page and the
CV. React + TypeScript on
TanStack Start with file-based routes, the testing and tooling of
[`dashboard/`](../dashboard), and plain CSS, no Tailwind. **Every page is
rendered to an HTML file at build time**, so its text is in the page source;
React then takes the page over in the browser. Hosted on Cloudflare Pages.

**[Bun](https://bun.com/) is the one tool**: it installs the dependencies, runs
every script and is the runtime they run on (`bunfig.toml`) — the build, the
unit tests, Playwright, Cucumber. Nothing in `make` needs Node. None of it
reaches the site: what is deployed is static files.

```
src/
  routes/             one file per page — TanStack Router, file-based
  routes/__root.tsx   the document around every page: <head>, footer
  routeTree.gen.ts    generated from routes/ by the Vite plugin, never edited
  router.tsx          the router; server.ts is the build-time renderer's entry
  app/                what every page shares: footer, theme toggle, ROUTES, page-meta,
                      the site's address (site.ts), icon and font paths (assets.ts)
  features/<page>/    a page's own components and data
  index.css           stylesheet entry point, @imports only
  styles/             tokens, fonts, reset, page, typography, components/
  paraglide/          the compiled messages — generated, not committed
content/              what the site says, apart from the app in src/
  cv/cv.md            the CV's source — edit this, not the components
  blog/<year>/        the blog's posts, one MDX file each, their pictures beside them
scripts/              the local preview server, and the check that Pages agrees with it
bunfig.toml           makes Bun the runtime of every script, not only the launcher
messages/en.json      every word of the interface, by key
project.inlang/       the locales, for Paraglide
vite/cv.ts            builds the CV page's data and QR codes from cv.md
vite/blog.ts          compiles each post's MDX, and serves its front matter apart
vite/sitemap.ts       robots.txt and the sitemaps, written into the build
vite/post-pictures.ts the posts' pictures: their own, video thumbnails and Commons photos
public/               copied to the site as is
  assets/fonts/       self-hosted Fira Mono (SIL OFL)
  assets/icons/       masked glyphs + favicon
  assets/cv/          the CV's pictures
  _headers            Pages response headers: hashed files are cached for good
tests/                vitest (blog/, cv/, i18n/, preview/), Playwright (e2e/), Cucumber (bdd/)
                      a component's own test lies beside it: src/**/<name>.test.tsx
links/                link.insuit.cz — see below
og/                   the Open Graph card's source
infra/                Terraform: Pages projects, some DNS records, zone settings
```

Every colour, size, spacing and duration lives in `src/styles/tokens.css` — the
other files only reference custom properties.

## Adding a page

1. `src/routes/<name>.tsx` with `createFileRoute("/<name>")` — the route tree
   regenerates while `make dev` runs. Its `head` takes `pageMeta(…)` for the
   title and the link-preview tags — every page needs it: without one a page is
   titled "Page not found", which is what the root route says until a page says
   otherwise.
2. The page itself in `src/features/<name>/`, rendering its own
   `<main className="wrapper">`.
3. Its path in `ROUTES` (`src/app/routes.ts`); link to it with `<Link>`. The
   build finds a page by following links from `/`; one that nothing links to is
   added to `pages` in `vite.config.ts`.
4. Its words in `messages/en.json` (below), an e2e spec and a Cucumber scenario.

Inside `src/`, import through the `@/` alias (`@/app/routes`), never a relative
path — oxlint rejects `./` and `../` there. A test reaches out of its folder
through an alias too: `@/`, `@tests/`, `@scripts/`, and `@plugins/` for `vite/`;
only `./` stays.

A path to an icon or a font under `public/` goes in `src/app/assets.ts`, not
into the component as a literal.

### A page with data

A `loader` runs at build time **and again in the browser** on every in-app
navigation, where there is no file system and no server. So data a page needs
has to be in the bundle: imported, or turned into a module at build time the
way `vite/cv.ts` does for the CV (`virtual:cv`). For a page per file —
`/blog/$slug` from a folder of markdown — that is `import.meta.glob` in the
loader, one chunk per post; the build finds each post by the link to it from
an index page.

### Writing a post

The blog is at `/blog`, linked from the home page's menu. A post is an MDX file in `content/blog/<year>/`, which is markdown
that takes JSX. The year folder is the year it was published, and it only keeps
the files in order. The address is the file's name alone, in lowercase letters,
digits and dashes: `2026/hello.mdx` is `/blog/hello`, or `/cs/blog/hello` if it
is written in Czech. So no two posts may share
a name, whatever their years, and the build stops on two that do. It opens with
its front matter:

```markdown
---
lang: en
hidden: true
published: 2026-10-06
title: Hello
description: One sentence, for the link preview.
updated: 2026-11-02
image: /assets/blog/hello.jpg
imageAlt: What the picture shows.
---
```

- `lang`, `hidden` and `published` come first, in that order; the tests hold
  every post to it. The rest follows in any order.
- `lang` is `en` or `cs`, the post's own language (`POST_LANGS` in
  `src/features/blog/post.types.ts`). The post is marked up in it, so a screen
  reader reads it right, and its `og:locale` says it too. A `cs` post has a
  Czech address and the interface around it is Czech. `/blog` lists the English
  posts only; `/cs/blog` lists both, an English one marked "angličtina" after
  its title. Each list's footer links to the other.
- `updated` is optional. Set it by hand when the content changes, not for a
  typo. It is shown under the title, as "updated today" or without the year while
  that is enough (`src/features/blog/updated-date.tsx`), and it dates the post in the sitemap and
  in `article:modified_time`. Git's dates would move on every typo, and CI
  checks out without history anyway.
- `image` and `imageAlt` are optional, and go together: the picture a shared
  link shows in place of the site's card, a 1200×630 file under 300 kB in
  the post's own folder, `content/blog/<year>/`. That one size serves Facebook, X and iMessage; keep
  what matters off the edges, some trim them. Commit only a picture we made or edited, under a
  licence that allows it, and credit it in the post.
- A picture beside a post, `.jpg`, `.png` or `.webp`, is served at
  `/assets/blog/<name>` (`vite/post-pictures.ts`), in the front matter and in the
  text alike. The year is not in the address, so name it after the post; two of one
  name stop the build, and so does a post naming one that is not there. In the text,
  the build gives it its size, so nothing moves when it loads, and a `.jpg` a blur
  to show until then. Save a `.jpg` as progressive (`jpegtran -copy all -progressive`).
- `medium` is optional: the address of the post's copy on Medium. A note for us, to
  know where else to make an edit; the page does not use it. The post here is the
  original, so the canonical link goes the other way: set it on Medium, in the
  story's settings, to the address here, once the post is no longer hidden.
- `translation` is optional: the name of the same post in the other language,
  which names this one back (`ahoj.mdx` and `hello.mdx` are such a pair). Each
  links the other under its title, in the other's language, and both name the
  two addresses with `hreflang` (the English one also as `x-default`), in their head and in the sitemap. The list shows
  the pair once, in the page's language. A hidden translation is offered only from
  a hidden post, so a link does not give it away. A translation that is missing,
  in the same language or that does not name this post back stops the build.
- `hidden: true` leaves a post out of the list and the sitemap and asks
  search engines to stay out: it is read by its address only. `/blog?qa=true`
  lists it anyway, marked, to check it before it is out. Its title and address
  are in the bundle all the same, so hidden is not secret. `hello.mdx` and
  `only-in-english.mdx`, an English post with no translation, are hidden posts
  kept for the tests.
- A post missing a required field, in the wrong year's folder, or updated
  before it was published stops the build.

A post uses a component without importing it, e.g. `<YouTube id="…" title="…" />`.
The components it can use are listed in `src/features/blog/components.tsx`. A
video waits as a play button over its thumbnail. `vite/post-pictures.ts` fetches the
thumbnail from YouTube when the site is built, keeps it in
`node_modules/.cache`, and writes it into the build, never into the repo. A
reader gets it from the site and asks YouTube for nothing until they press
play. A thumbnail that cannot be fetched stops the build. A video filmed upright,
such as a Short, takes `portrait`, for a 9:16 frame: `<YouTube id="…" title="…" portrait />`.
`<Instagram id="…" title="…" />` waits the same way, showing its title;
`id` is the part after `/p/` or `/reel/` in the post's address. `blur="data:…"`
puts a blurred hint of its picture under the button, 32×18 pixels made from a
16:9 screenshot of it, kept out of `content/`: `cwebp -resize 32 18 shot.png -o tiny.webp`, then
`base64 -i tiny.webp` after `data:image/webp;base64,`.
`<PhotoHint commons="…" alt="…" title="…">words</PhotoHint>` puts a photo from
Wikimedia Commons behind a few words, fetched the same way; `commons` is the
photo's Page ID there, and `title` names its author and licence. MDX
itself is JavaScript, so a component's types are checked in its own `.tsx`
file and not in the post.

A component one post needs is imported by that post, under its front matter, and its
code loads with that post only, its styles with the blog's (`blog.css`): `AnnotatedLetter` (`src/features/blog/annotated-letter.tsx`)
shows a letter beside a numbered list of what is wrong with it. Draw the numbers in the
picture as white on `#a05d5d` discs, as the list has them; an item is `1. **What** Why it matters.`
`width` and `height` are the picture's own size.

`<Postscript day="2026-12-29">…</Postscript>` holds what happened after the post was
written, in a frame with its day, so the original stays as it was. Its text goes
on lines of its own, a blank one above and below; set `updated` with it.

A heading takes a short anchor of its own, `## A long title [#short]`, linked as
`/blog/<slug>#short` (`/cs/blog/…` in a Czech post). Rewording the title keeps the link working.

In a Czech post, a one-letter word (v, k, s, z, o, u, a, i) is kept off the end
of a line by a no-break space the build puts after it, in the text and the title
(`src/features/blog/nbsp.ts`), so nobody types `&nbsp;`.
In a post in either language, a number is kept with its unit (59 %, 200 Kč,
9 million) and its thousands (3 432) the same way; a new unit goes on the list in
that file. Both have to be in one run of text: `**59** %` is not held. Code is left as it is.
The text of a post in either language hyphenates at the end of a line; headings,
code and links do not.

`vite/blog.ts` compiles each post with `@mdx-js/rollup` into a component of its
own. The list carries only the front matter. Each post is a chunk of its own,
yet the build writes its whole text into the page's HTML file. While `make dev`
runs, an edit recompiles that one post.

### Sitemaps

The build writes `robots.txt`, which points at `sitemap.xml`. That is an index
linking `sitemap-pages.xml` and `sitemap-blog.xml`, all on the build's own
`SITE_URL` (`vite/sitemap.ts`). The blog's sitemap lists every post. The
pages' sitemap is a list kept by hand, and it leaves out `/cv`, which asks
search engines to stay out. `make e2e` fails on an address in a sitemap that
is missing or says `noindex`.

### Rendered twice

A page is rendered twice: at build time, where there is no `window`, and in the
browser. Anything that needs the browser — `document`, `localStorage`,
`matchMedia` — goes in an effect or an event handler, and the first render has
to come out the same in both places. `make e2e` fails on a page where it does
not: on the built site for elements and text, and on the dev server
(`tests/e2e/dev/`) for attributes, which only React's development build
reports.

## Localisation

Every word of the interface is a key in `messages/en.json`, used through
Paraglide: `m.home_heading()`, `m.common_video_play({ title })`. A missing key is a
type error. Keys are `<area>_<thing>` — `common_`, `home_`, `hire_`, `contact_`, `cv_`,
`not_found_` — and name the thing, not where it sits.

There are two locales, English and Czech, and `make test` fails until each has
every key. The address alone says which one a page is in: `/cs/…` is Czech
(`localeAt` in `src/app/routes.ts`), asked by `src/server.ts` when the page is
built and by `src/router.tsx` in the browser. Nothing is remembered and nobody is
redirected by their browser's language. So far only posts, the list of posts
(`/cs/blog`, the same list with the page around it in Czech) and the page for
an unknown address are under `/cs/`; the other pages exist in English only.

Not in the catalogue: the CV itself, which is content and lives in `cv.md`, and
the names of the services on the contact page.

## Accessibility

The target is WCAG 2.2 AA. `tests/e2e/common/a11y.spec.ts` runs axe on every
page and with each dialog open, in both themes, and fails on a violation — so a
new page is scanned without being listed. What axe cannot judge is worth a look
by hand when a page changes:

- **Names.** A picture beside the text that names the same thing takes
  `alt=""`, or its description is read out as part of the name (the CV's cards).
  A link that opens a new tab says so in a `.visually-hidden` span.
- **Focus.** Every control shows keyboard focus with more than a faint fill. A
  client-side navigation moves focus to the new page's `<main>`.
- **Landmarks.** Two `<nav>`s on one page each get an `aria-label`.
- **Language.** A passage in another language is wrapped in `<span lang="…">`,
  in `cv.md` too; names of institutions are left as they are.

## URLs

Flat files decide them: `contact.html` is served at `/contact`, and both
`/contact/` and `/contact.html` 308 to it. There is no trailing slash and no
`.html`. An unknown address gets `404.html` with a 404, under `/cs/` the Czech
`cs/404.html`: Pages takes the nearest one up.

`/cv` is kept out of search engines by its own `<meta name="robots">`.

Files Vite names by a hash of their content are written to `/_build/` and
cached for good (`public/_headers`); the pages and `public/assets`, whose names
never change, are asked for again on every visit.

That is also why `make preview` — and the tests — do not use a plain static
server, which 404s on every URL the site links to. `scripts/preview.ts` serves
`dist/client` by Pages' rules: the ones above, and `_headers`. It is this
repo's own reading of them, because Cloudflare's local server
(`wrangler pages dev`) needs Node — under Bun it never answers. So that the two
cannot drift apart unnoticed, CI asks each PR's real preview on Pages the same
questions (`make smoke`, below).

## Which version is live

Every page carries `<meta name="commit" content="…">`: the commit it was built
from. View the source, or ask:

```bash
curl -s https://www.insuit.cz | grep -o '<meta name="commit"[^>]*>'
SMOKE_COMMIT=<commit> make smoke ARGS=--project=site   # fails unless it is that one
```

CI does the second after every deploy — a PR's preview and production alike —
and the PR comment names the commit its preview was built from.

## Smoke tests

`make smoke` asks the live sites what a visitor would: Playwright, but over
plain HTTP with no browser and no local server, so it has its own config
(`playwright.smoke.config.ts`) and `make e2e` never runs it. The specs live in
`tests/smoke/`, one Playwright project each, so a caller runs the part that
applies to it:

| Project   | Asks                                                                                        | Run                                        |
| --------- | ------------------------------------------------------------------------------------------- | ------------------------------------------ |
| `site`    | `SMOKE_URL` (www by default): every page in `ROUTES`, 404, caching, every file the CV names | after a deploy, on a PR's preview, nightly |
| `links`   | every code in `links/_redirects` on link.insuit.cz                                          | after a deploy, nightly                    |
| `targets` | every short link's target, fails on 404/410                                                 | nightly only — other people's sites        |

Nightly is `.github/workflows/insuit-smoke.yml`, at 02:00 UTC (4:00 in Prague
in summer, 3:00 in winter). A failed scheduled run emails whoever last changed
the schedule. A new check goes into the spec of the thing it asks, or a new
spec with its own project.

## The CV

`content/cv/cv.md` is the source. `vite/cv.ts` turns it into the page's
data — served to the app as `virtual:cv` — on `make dev` (again on every edit)
and on `make build`: prose is rendered to HTML, every `####` is a project with
its pictures, video and links as data, and each link gets a QR code for print.
The pictures live in `public/assets/cv/`, each under 150 KB (`make images`).

A card or a gallery shows a picture about 240 px wide, so the build also writes
a 480 px WebP of every wider picture to `public/assets/cv-thumbs/` (not
committed), with Bun's own image reader — `Bun.Image`, no image library. The
full picture is fetched only when it is opened.

## Local

```bash
make           # list the targets
make install   # the dependencies (bun install)
make dev       # http://localhost:4321, hot reload
make preview   # the built site, served by Pages' rules, http://localhost:8788
make qa        # images, typecheck, oxfmt, oxlint, unit tests
make e2e       # Playwright against the built site; make e2e-head to watch it
make bdd       # Cucumber, likewise
make build     # dist/client — what gets deployed
```

`make dev` and `make build` take four values from the environment, all
optional locally:

- `CONTACT_EMAIL` — the address on /contact; a placeholder without it.
- `VITE_CF_BEACON_TOKEN` — Web Analytics; no beacon without it, so a local visit
  is never counted.
- `VITE_GTM_ID` — the Google Tag Manager container (`GTM-…`); no container
  without it, so a local visit is never counted either. The deploy sets it.
- `VITE_SITE_URL` — where the build will live, for the addresses its pages give
  for themselves (`og:url`, the link-preview picture). `https://www.insuit.cz`
  without it; CI sets it to the preview's address for a PR.

With Tag Manager on and a page-view tag in the container, a page load is one
page view. A link inside the site swaps the page without loading a document, so
the app pushes a `page_view` event to `dataLayer` with `page_path`,
`page_location` and `page_title` (`src/app/gtm.ts`). In GTM, trigger the
page-view tag on **All Pages** plus a **Custom Event** trigger named
`page_view` for those. Do not use the **History Change** trigger as well: it
would count an in-app navigation twice.

## Bootstrap (once)

1. `insuit.cz` must be a zone in the Cloudflare account (nameservers pointed at CF).
2. Create the R2 bucket that holds Terraform state:

   ```bash
   make bucket
   ```

3. Create an API token — My Profile → API Tokens — with:

   | Scope                | Permission                     | For                        |
   | -------------------- | ------------------------------ | -------------------------- |
   | Account              | Cloudflare Pages · Edit        | deploying the sites        |
   | Account              | Account Settings · Read + Edit | the Web Analytics site     |
   | Zone: insuit.cz only | Zone Settings · Edit           | email obfuscation          |
   | Zone: insuit.cz only | DNS · Edit                     | the records, see below     |
   | Zone: insuit.cz only | Zone WAF · Edit                | the rules on git.insuit.cz |

   Tick **both** Read and Edit on Account Settings. Unlike most Cloudflare
   permissions, Edit does not include Read here: Edit alone creates the site but
   every later refresh of it fails with a 403, and Read alone can't create it
   (cloudflare/terraform-provider-cloudflare#3234). Apex and www
   DNS stay manual (see the cutover section).

4. Create an R2 token scoped to **Object Read & Write on `insuit-cz-tf-state`
   only** — R2 → Manage API tokens.

GitHub repo **secrets**:

- `INSUIT_CZ_CF_API_TOKEN` — Cloudflare API token
- `INSUIT_CZ_R2_ACCESS_KEY_ID` — R2 token, scoped to this bucket
- `INSUIT_CZ_R2_SECRET_ACCESS_KEY` — R2 token secret

GitHub repo **variables**:

- `INSUIT_CZ_CF_ACCOUNT_ID` — Cloudflare account ID (same account as pollos)
- `INSUIT_CZ_CF_ZONE_ID` — insuit.cz zone ID (the zone's Overview page)
- `INSUIT_CONTACT_EMAIL` — the address on /contact, filled in at deploy so it
  isn't in the repo

State lives in its own bucket with its own token rather than sharing pollos's,
so neither project's credentials reach the other's state.

## CI/CD

Push to `main` touching `insuit/infra/` → `.github/workflows/insuit-infra.yml`:
`terraform apply` of what `infra/*.tf` on `main` declares, nothing else in the
zone. Only this run applies: after a failed one, or an edit made by hand in
Cloudflare, start it again.

Push to `main` touching anything else in `insuit/`, except tests and `*.md`
outside `content/` → `.github/workflows/insuit-deploy.yml`:

1. `make build`, with the Web Analytics token from `terraform output` and the
   `INSUIT_CONTACT_EMAIL` variable in its environment. The address is the one
   thing left out of the prerendered HTML: it is in the bundle base64-encoded
   and shown once the page runs, so no deployed file has it as text.
2. `wrangler pages deploy` of `insuit/dist/client`, then of `insuit/links`.
3. The smoke tests, against both live addresses.

Editing either workflow starts nothing, and the deploy does not wait for the
apply. Start the deploy by hand (`gh workflow run insuit-deploy.yml`):

- after a change to the Web Analytics site or to a Pages project;
- after an edit of that workflow which should reach the site;
- when a deploy failed and its fix touched only tests, `infra/` or a workflow.

The apply is `gh workflow run insuit-infra.yml`. On a new account it goes first:
the deploy needs its Pages projects and its token.

PRs run `.github/workflows/insuit-ci.yml` — `make qa`, the e2e and Cucumber
suites against the built site, and `terraform fmt`/`validate`. The Cucumber
report is published to reports.cucumber.io, its link in the "Feature tests" log
for 24 hours, and kept 14 days as the run's `cucumber-report` artifact. When the feature
tests fail on a PR, the link is also commented on it. Each PR from a branch of this
repo is also uploaded to Pages under its branch name, and the preview's address
is posted on the PR: the project is fed by direct upload, so Cloudflare builds
no previews of its own. A preview is the build the tests ran against: its
pages name the preview's own address, link-preview card included, and it has no
analytics token, no Tag Manager container and the placeholder contact address.
Once the PR is closed, `.github/workflows/insuit-previews-cleanup.yml` deletes it.

## DNS in code

`infra/dns.tf` holds the records nothing else recreates: the Google Workspace MX
and the two verification TXT. `infra/main.tf` has the link.insuit.cz CNAME and the
Maven Central TXT. The rest of the zone is not declared, so Terraform leaves it alone.

Never commit a BIND export of the zone. The repo is public, and the export holds
what Cloudflare's proxy hides: the origin IP, the Tunnel UUIDs and the tailnet name.

## DNS cutover (manual, deliberate)

`insuit.cz` is a live, hand-curated zone: Google Workspace MX, nine Tunnel
CNAMEs, a GitHub Pages CNAME, a proxied wildcard, and existing Redirect Rules.
Terraform never touches records it doesn't declare, so none of that is at risk —
but the apex and `www` need changing by hand, because two collisions make them
unsafe to automate:

- Both already hold **A + AAAA** records. A CNAME cannot coexist with A/AAAA on
  the same name, so a declared `cloudflare_dns_record` would fail the apply.
- Cloudflare allows **one ruleset per phase per zone**. Managing
  `http_request_dynamic_redirect` in Terraform would overwrite _every_ Redirect
  Rule in the zone, including the live `www.insuit.cz → github.com/landsman` one.

Today the domain serves: `insuit.cz` → 301 → `www.insuit.cz` → 301 →
`github.com/landsman`.

To point it at this site, in the Cloudflare dashboard:

1. **Redirect Rules** → delete (or disable) the `www.insuit.cz →
   github.com/landsman` rule. Keep the apex→www rule; it's the direction this
   site's `og:url` already assumes.
2. **DNS** → delete the A and AAAA records on `www.insuit.cz`, and replace them
   with `CNAME www → insuit-cz.pages.dev`, proxied.
3. **Workers & Pages → insuit-cz → Custom domains** → add `www.insuit.cz`.
4. Leave the apex A/AAAA and the `*` wildcard alone — the apex→www rule fires at
   the edge before origin, so the apex never needs to reach the origin.

Verify with `curl -sI https://www.insuit.cz` before and after.

## link.insuit.cz (the printed CV's QR codes)

The printed CV shows each project link as a QR code. The code does not hold the
link itself but `https://link.insuit.cz/<code>`, which redirects to it — so a
link can change after the CV is printed, and every copy still works.

- **`links/_redirects` is kept by hand** — one `/<code> <target> 302` rule per
  link. It is the whole link.insuit.cz site, together with `links/404.html`.
  Two sections: readable profile links (`/github`, `/linkedin`, `/x`, …) to use
  anywhere, and the CV's QR codes.
- The build gives each project link in `cv.md` the code whose target is that
  link. A link with no rule stops the build and prints a rule to add, so a
  QR code never leads nowhere.
- To send a printed code elsewhere: change its target in `links/_redirects`
  and the link in `cv.md` to match. Never delete or reuse a printed code.
- `links/` is its own Pages project, `insuit-links` (Terraform), deployed by
  the same workflow. Its own project because Pages redirect rules match the path
  only: on `insuit-cz` they would fire on `www.insuit.cz/<code>` as well.
- The custom domain and its proxied CNAME are in Terraform too. Unlike `www`,
  `link` had no record of its own, so there is nothing to collide with, and the
  specific name takes precedence over the `*` wildcard. Without it the wildcard
  answers, and every QR code is a 404.
- The `links` and `targets` smoke tests ask the live domain each code, and
  each target whether it is still there (see Smoke tests).

Locally: `npx wrangler pages dev links --port 4322`, then
`curl -sI http://localhost:4322/<code>`. This is the one command here that
needs Node: Cloudflare's local server does not answer under Bun.

## Ports

None — not self-hosted. If it ever moves onto the Pi, `dist/client` goes into
`nginx:alpine` with `try_files $uri $uri.html` and `404.html` as the error page;
claim a port in [`.docs/PORTS.md`](../.docs/PORTS.md) then.
