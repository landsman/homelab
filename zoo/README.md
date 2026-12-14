# zoo

The backend of [landsman/zoo](https://github.com/landsman/zoo) on one pollos box, behind a Cloudflare Tunnel. The stack
(app, PostgreSQL, tunnel connector), its deploy, backup and restore scripts travel with each release of that repo, in its
`deploy/` folder; its `.docs/plan/deploy-pollos.md` says why it is shaped this way. This folder is the part that is
about the box and the laptop: bootstrap, secrets, the commands you run.

Nothing here deploys by itself. Merging the Terraform applies it (`pollos-deploy.yml`), which creates a tunnel, a DNS
record, a rate limit, a bucket and monitors, and starts nothing on a box.

## Ports

No host port: the app listens on `8080` inside a private Docker network and only `cloudflared` reaches it. The database
is on an `internal` network with no route out.

## What exists, and where it is defined

| What | Where |
|---|---|
| tunnel `zoo-api`, DNS `zoo-api.pollos.cz`, rate limit, R2 bucket `zoo-backups` (EU), monitor, two heartbeats | [`pollos/infra/zoo.tf`](../pollos/infra/zoo.tf) |
| `/srv/zoo`, the backup timer, `put-secret.sh`, `install-release.sh` | [`bootstrap.sh`](bootstrap.sh), [`box/`](box) |
| the stack, `deploy.sh`, `backup.sh`, the drill | the release's `deploy/` folder (zoo repo) |

The hostname is provisional: the product's own domain is not chosen. Changing it is `local.zoo_host` in `zoo.tf`, an apply,
and the app's base URL.

## First time, in this order

Each step is a command or says what to click, with where the value ends up.

1. **Merge the Terraform PR.** Check the Better Stack monitor count first: the free plan allows 10 and this adds one
   (see `pollos/infra/CAVEATS.md`). A zone has one rate limiting ruleset: if the apply says it exists, import it
   (`terraform import`), keep its other rules in `zoo.tf`.
2. **An `age` key**, on the laptop: `age-keygen -o zoo-backup.key`. The public key goes to step 5. Put the whole file in
   1Password as the item `zoo age key`, field `credential`, then delete the file.
3. **An R2 API token, by hand** (Cloudflare dashboard, R2, Manage API tokens): Object Read and Write, this bucket
   only, never the account token. Then the item `zoo backup.env`, field `credential`, holds these lines:
   ```
   RCLONE_CONFIG_R2_TYPE=s3
   RCLONE_CONFIG_R2_PROVIDER=Cloudflare
   RCLONE_CONFIG_R2_ACCESS_KEY_ID=<access key id>
   RCLONE_CONFIG_R2_SECRET_ACCESS_KEY=<secret>
   RCLONE_CONFIG_R2_ENDPOINT=https://<account id>.eu.r2.cloudflarestorage.com
   ZOO_BACKUP_HEARTBEAT_URL=<backup url from make -C pollos/infra zoo-heartbeats>
   ```
   Whether this token cannot delete is Cloudflare's to say (tokens are Object Read and Write or Read only), so the
   bucket's lifecycle rules, not the token, remove old dumps. Check the token's scope in the dashboard once.
4. **1Password items** `zoo <name>`, field `credential`, for each of `db_admin_password`, `db_owner_password`,
   `db_app_password`, `db_backup_password` (random, 32 hex), `zoo_auth_tokens` (comma separated static tokens, one per
   household member), `sentry_dsn` (a new DSN; the one committed in the app's repository is revoked), `tunnel_token`
   (`make -C pollos/infra zoo-tunnel-token`), and `backup.env` from step 3. `ZOO_OP_VAULT` names the vault.
5. **Bootstrap the box** (default `gus.pollos`; check `docker stats` and free disk on `gus` and `mike` first, and never a
   CI runner box, `ZOO_BOX=mike.pollos` to choose):
   ```sh
   ZOO_AGE_RECIPIENT=age1... make zoo-bootstrap
   ZOO_OP_VAULT=<vault> make zoo-secrets
   ```
   `zoo-secrets` is safe to run again; a rotation is this command and a restart (the table in the zoo repo's
   `deploy/README.md` says what each costs).
6. **Make the image public, once.** The first release push creates a private GHCR package; set it to public in the
   package's settings so the box pulls without a login.
7. **A release** (zoo repo): `git tag v0.1.0 origin/main && git push origin v0.1.0`, wait for the workflow, then
   ```sh
   make zoo-deploy TAG=v0.1.0
   make zoo-status
   curl -s https://zoo-api.pollos.cz/actuator/health/readiness
   ```
   The answer is `{"status":"UP"}` and nothing else. A deploy is 20 to 60 seconds of 502; the script refuses
   02:55 to 03:40 UTC and 03:25 to 05:25 box time (patching and reboots).

## Every release, and when something is wrong

```sh
make zoo-deploy TAG=v0.2.0       # dumps first, stops if the dump fails, waits for ready, goes back by itself if not
make zoo-rollback                # the image before the current one
make zoo-status
ssh gus.pollos 'cd /srv/zoo/deploy && docker compose logs --tail 100 app'
```

A restore is in the zoo repo's `deploy/README.md`: it ends with a new sync epoch, which makes every phone resync, and says
what that loses.

## Monthly: the restore drill

The `age` key is only in 1Password, so the drill runs here:

```sh
ZOO_OP_VAULT=<vault> ZOO_DRILL_SOURCE=r2:zoo-backups/daily ZOO_DRILL_HEARTBEAT_URL=<drill url> make zoo-restore-drill
```

It needs `age`, `rclone` and Docker; the remote's credentials come from the `zoo backup.env` item. A passed drill pings the heartbeat; no
ping in 35 days plus a week emails.

## Checks

`make -C zoo ci` runs shellcheck and the stub tests (`zoo.test.sh`, `bootstrap.test.sh`); no box or network is touched.
