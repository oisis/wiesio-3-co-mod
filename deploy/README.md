# Deploying the relay

The relay is one static binary in a `FROM scratch` image, UDP 40100, IPv4 only, one instance per group. It limits
members per source IP (`--max-per-ip`, default 8), so the players' real source address must reach the container.
Everyone, the relay included, runs the same version (`VERSION`). Plain Docker: see CLAUDE.md, "Toolchain and commands".

The OVH k3s cluster (single node, flannel + portmap, ServiceLB disabled, ufw active) is managed by Argo CD from
`github.com/oisis/iac-ovh`. Chart: `deploy/helm/witcher3-coop-relay`.

## Design

- Exposure: the cluster's shared Traefik (Argo app `traefik` in `iac-ovh`, namespace `traefik`) has a UDP
  entryPoint `w3pvp` (40100/udp) -> `IngressRouteUDP` -> ClusterIP Service -> relay pod. The cluster's Service is
  NodePort with range 80-32767, so 40100 cannot be a nodePort: Traefik publishes it with `hostPort: 40100`, outside its
  Service. Two pods cannot hold the hostPort on the one node, so the Traefik DaemonSet rolls with `maxSurge: 0,
  maxUnavailable: 1` (a few seconds without ingress per rollout). The relay pod has no hostPort.
- Traefik's UDP proxy holds 2 x 64 KiB buffers per client address:port until the session times out, so a flood
  from random source ports costs Traefik memory and could take the HTTPS sites down with it. Traefik's memory limit
  went from 64Mi to 160Mi for this, and the short `udp.timeout` bounds how long a session pins memory. The router and
  service show in the Traefik dashboard under UDP.
- Source IP: through the proxy every player arrives from the Traefik pod's IP (one source port per player session),
  so `--max-per-ip` cannot work as one: `relay.maxPerIp` defaults to 256, which caps all players together (the relay's
  table, `MAX_MEMBERS`, is 1024) and keeps Traefik's UDP buffers (2 x 64 KiB per session, above) within its memory
  limit. One address can fill all 256; a host-level connection limit (iptables connlimit/hashlimit on the node) is a known
  follow-up. A member is keyed by address + port and the JOIN cookie covers address + port, so players stay distinct
  and the per-member rate limits still apply. Real client IPs are not visible in the relay log.
- Session timeout: Traefik keeps a UDP session (client port -> backend socket) for `udp.timeout` (default 3s) after
  the last packet; the `w3pvp` entryPoint sets 10s. After it expires the next packet gets a new backend source port,
  i.e. a new member on the relay (a re-join).
- A NetworkPolicy confines the pod: ingress only UDP 40100 and egress only UDP, both only to and from the pods of
  Traefik (`networkPolicy.traefikNamespace` and `networkPolicy.traefikPodLabels`). Needs a CNI that enforces policies.
- Hardening mirrors `RELAY_HARDENING` (`tools/test/relay.sh`): read-only root fs, all caps dropped, uid 65534,
  64Mi memory limit; plus a 500m CPU limit so a flood cannot starve the shared node. `--pids-limit=16` has no pod
  field (kubelet `podPidsLimit`).
- The image tag defaults to the chart's `appVersion`, which equals `VERSION`.

## Release

1. Bump `VERSION` and `deploy/helm/witcher3-coop-relay/Chart.yaml` (`appVersion` = `VERSION`; chart `version` for any chart change)
   and add a `## <VERSION>` section to `CHANGELOG.md` (what changed for players; the release page shows it, and the
   release job fails without it); merge to `main`.
2. Tag `v<VERSION>` on `main`. CI (`.github/workflows/build.yml`, job `image`) builds the image from the release zip
   and pushes `ghcr.io/oisis/witcher3-coop-relay:<VERSION>` (no `latest`).
3. In `iac-ovh`: copy the chart over `charts/witcher3-coop-relay/` (same as kickabout) and set `chart_version` of
   `witcher3-coop-relay` in `apps/app-of-apps/values/app-of-apps.yaml.gotmpl` and the default in
   `apps/witcher3-coop-relay/helmfile.yaml.gotmpl` to the new version. Commit and push; Argo CD syncs.

## One-time setup

- Make the ghcr package public (GitHub: Packages, `witcher3-coop-relay`, Package settings, Change visibility), so the
  node pulls without a secret. It is linked to this repo by the `org.opencontainers.image.source` label.
- OVH Network Firewall: allow UDP 40100 inbound. This is the gate: hostPort traffic is DNATed in PREROUTING and
  forwarded, so ufw (INPUT) does not see it and no ufw rule is needed. If an outside client cannot reach the relay,
  check `sudo iptables -t nat -S CNI-HOSTPORT-DNAT` and `sudo iptables -S FORWARD` on the node.

## Verify

```bash
ssh oisis-ovh kubectl -n witcher3-coop get pods,deploy
ssh oisis-ovh kubectl -n witcher3-coop logs deploy/witcher3-coop-relay      # expect a "listening" line
```

```bash
ssh oisis-ovh kubectl -n witcher3-coop get ingressrouteudp,svc,networkpolicy
ssh oisis-ovh kubectl -n traefik logs ds/traefik | grep -i w3pvp            # no errors for entryPoint w3pvp
```

From outside: a real client with `witcher3-coop.ini` pointing at `<public IPv4>:40100`; the relay log shows a member
joining from the Traefik pod's address (expected, see Design). (`nc -u -z` is inconclusive for UDP. `out/fakeclient --host <public IPv4> --port 40100 --session 0x<16 hex digits> --seconds 0`
joins from outside: `ACK` means the relay answers, `RELAY-VERSION x.y.z` and `REJECT version` (exit 3) mean it runs another version. From the host
itself it proves the port mapping, not the firewall. The in-game scenarios run against this relay with `RELAY_TARGET=ovh`,
see `docs/testing.md`.)

## Monitoring

The relay has no port or endpoint for it. It prints one line to its log every 60 seconds (`--stats-every S`, 1 to 3600):

```
stats up=3600 sessions=2 members=5 in=41200 out=96000 joins=3 leaves=2 timeouts=0 rejects=1/0/0 limited=0 suppressed=0
```

```bash
ssh oisis-ovh kubectl -n witcher3-coop logs deploy/witcher3-coop-relay | grep '^stats'
```

- `up`: seconds since the relay started.
- `sessions`, `members`: right now. A session is one routing id, a member one player.
- The rest count packets and events since the previous stats line.
  - `in`: packets received that decode. `out`: packets sent, a forwarded packet once per recipient.
  - `joins`, `leaves`, `timeouts`: members added, members that sent LEAVE, members dropped for silence.
  - `rejects=<version>/<full>/<cookie>`: JOIN refusals by reason; `cookie` counts JOIN_COOKIEs with a wrong or stale cookie, which get no reply (spoofed sources, or a client that took more than the cookie's lifetime).
  - `limited`: packets dropped by the per-member rate limit.
  - `suppressed`: log lines left out by the log budgets (a flood of log lines).
- The line has no addresses or session codes.

The chart passes `--max-per-ip` and `--mod-version` from `values.yaml` but no `--stats-every`, so the default of 60
applies.

Alert on:
- No `stats` line for 3 minutes: the relay is down or stuck.
- `rejects` version rising: players run another release than the relay.
- `limited` rising: a client floods the relay.

## Rollback

Revert the `iac-ovh` commit (chart + `chart_version`) and let Argo CD sync, or in the Argo CD UI roll back the
Application. The previous image tag stays in ghcr. Players need the matching mod version, so a rollback of the relay
means the mod version of that release.
