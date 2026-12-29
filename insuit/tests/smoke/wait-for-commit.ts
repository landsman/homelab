// Every page carries <meta name="commit">. With SMOKE_COMMIT set, the run waits
// until the site says it is that commit, so a deploy that did not land, or has
// not reached the address yet, fails here instead of passing on the old one.
// Pages answers with the old and the new site in turn for some seconds while a
// deploy rolls out, so one answer is not enough: it takes IN_A_ROW of them.
const IN_A_ROW = 5

export const commitOf = (html: string) => html.match(/<meta name="commit" content="([^"]*)"/)?.[1]

export default async function waitForCommit() {
  const commit = process.env.SMOKE_COMMIT
  if (!commit) return
  const site = process.env.SMOKE_URL?.replace(/\/$/, '') ?? 'https://www.insuit.cz'
  let serving: string | undefined
  let streak = 0
  for (let attempt = 0; attempt < 30; attempt++) {
    const response = await fetch(site + '/').catch(() => null)
    serving = response?.status === 200 ? commitOf(await response.text()) : undefined
    streak = serving === commit ? streak + 1 : 0
    if (streak === IN_A_ROW) return
    await new Promise(resolve => setTimeout(resolve, 3000))
  }
  throw new Error(
    `${site} did not settle on commit ${commit}, it last served ${serving ?? '(none named)'}`
  )
}
