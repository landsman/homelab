# The intake

Apps on other boxes push their metrics and logs here over OTLP. Each box has a token, and the token decides who the
data is: [`config.alloy`](config.alloy) stamps the namespace and environment, keeps the box's service name only when
[`services/`](services) lists it, and its instance only in the token's own form (`beta-1`, anything else
`beta-invalid`). Every other attribute is cut to a list, and metrics to [`allow/`](allow). Logs go to the token's
Loki tenant and metrics to Prometheus, both through the [gateway](../gateway). Nothing queues here: a write that
fails goes back to the box as an error, and the box keeps it in its own queue.

It runs in a container of its own on a network with the gateway alone, since it parses whatever the tailnet sends.

| Tenant | Box pushes to | Port on the Pi |
|---|---|---|
| `zoo-beta` | `https://zoo-intake.<tailnet>.ts.net/zoo-beta/v1/metrics`, `/v1/logs` | `127.0.0.1:3216` |

`svc:zoo-intake` (`pollos/infra/tailscale.tf`) is reachable from `tag:zoo` and admins only, not `tag:pollos`, which
the CI runners carry. `make serve` publishes a path per tenant; serve strips it before the intake sees the request.

## The lists

`allow/<namespace>.txt`: a metric name prefix per line, or a whole name with a trailing `$`. `services/<namespace>.txt`:
a service name per line. No comments and no empty lines: each list becomes one regex, and an empty alternative
matches everything, so `make check` refuses them. Alloy rereads both without a restart, so a metric is a line in a
reviewed PR and a deploy.

The box scrapes the app's `/actuator/prometheus` and sends what it reads, so a name in the allowlist is the one that
page shows. Without type metadata every series arrives as a gauge, so Prometheus adds no suffix, and a histogram or a
summary arrives as one gauge per `le` or `quantile`. Dashboards and alerts use the names Prometheus holds, read from
`/api/v1/label/__name__/values` after the first push.

## A token

The box's token comes from 1Password and goes in `secrets/intake/<tenant>.token` on the Pi, owner-only, before the
deploy that adds the tenant: `make credentials` refuses to build without it.

```bash
# on the Pi, as the Docker user, in the stack folder
umask 077; mkdir -p secrets/intake
op read 'op://<vault>/<item>/token' > secrets/intake/zoo-beta.token   # or paste it
make credentials && docker compose restart intake
```

A rotation, without a window of 401s (the box does not retry one, it drops the batch):

1. The new token in `secrets/intake/zoo-beta.next.token`, and a second block in `config.alloy` for the same tenant
   with `token = "zoo-beta.next"`, a port of its own, published in `compose.yml` and `make serve` under a path of its
   own. Deploy.
2. Give the box the new URL and token.
3. Move the new token into `zoo-beta.token`, point the box back at the first path, remove the second block, deploy.

The gateway's passwords are made on the Pi (`../gateway/users.txt`). Rotating one is deleting its file in `secrets/gateway/passwords/` and `make
deploy`. Grafana reads its password only at start, so `docker compose restart grafana`, and `journal.sh install`
again for the journal's.

## A tenant

A `tenant` block in `config.alloy`, its port in `compose.yml` and `make serve`, a writer `write:<tenant>` and a
Grafana reader `grafana-<tenant>` in [`../gateway/users.txt`](../gateway/users.txt), a datasource in
`grafana/provisioning/datasources/`, its limits and retention in `loki/overrides.yml`, its alerts in
`prometheus/rules/`, and the token above.

## After a deploy, from the tailnet

`make test` runs all of this against the pinned images (`stack.test.sh`), not the tailnet. Once deployed:

```bash
# from a node tagged tag:zoo: a push without the token is 401
curl -s -o /dev/null -w '%{http_code}\n' -X POST https://zoo-intake.<tailnet>.ts.net/zoo-beta/v1/metrics
# with it, an empty push is 200. A 404 means serve kept the /zoo-beta prefix; the 401 above cannot tell
curl -s -o /dev/null -w '%{http_code}\n' -X POST -H 'Content-Type: application/json' -H "Authorization: Bearer $(cat token)" \
  -d '{}' https://zoo-intake.<tailnet>.ts.net/zoo-beta/v1/metrics
# from a node tagged tag:pollos only: no answer at all
curl -m 5 https://zoo-intake.<tailnet>.ts.net/zoo-beta/v1/metrics
```

Whether a `tag:pollos` rule reaches a `svc:` address is not documented, so the second one is the proof.
