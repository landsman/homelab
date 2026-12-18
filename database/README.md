# Database

PostgreSQL running in Docker on Raspberry Pi. Browse it from another device, with Adminer Desktop, over Tailscale.
A single postgres instance hosts multiple databases — no separate containers per app needed.

## Setup

Copy `.env.example` to `.env` next to `compose.yml` and fill it in, then `make up`.

The cluster starts empty in the volume `database_postgres`. The older `database_postgres17-data` volume holds a Postgres 17 cluster with no databases of its own and is not used.

## Usage

```bash
make up       # start
make down     # stop
make logs     # follow logs
make psql     # open postgres shell
make backup   # run backup manually
make restore FILE=database-backup-YYYYMMDD_HHMMSS.sql.gz
make cron-install                                 # register daily backup cron job (fails if already exists, run: crontab -l | grep database)
```

## Ports

- `5432` — PostgreSQL

It listens on the Pi's Tailscale address only, never on the LAN.

## Adding a new database

```bash
make create-db DB=myapp
```

Then connect your app using:
```
host=<pi>  port=5432  user=postgres  password=<from .env>  dbname=myapp   # over Tailscale
```

## Backup

Backups are stored in `/home/containers/backup/database` as `database-backup-YYYYMMDD_HHMMSS.sql.gz`.
Uses `pg_dumpall` — backs up **all databases** while running, no downtime required.
The last 14 days are retained; older files are deleted automatically.

### Cron (daily at 4am)

```bash
make cron-install
```
