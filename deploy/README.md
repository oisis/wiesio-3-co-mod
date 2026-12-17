# Deploying the relay

The relay is one static binary in a `FROM scratch` image, UDP 40100, IPv4 only, one instance per group. It limits
members per source IP (`--max-per-ip`, default 8), so the players' real source address must reach the container.
Everyone, the relay included, runs the same version (`VERSION`). Plain Docker: see CLAUDE.md, "Toolchain and commands".

The OVH k3s cluster (single node, flannel + portmap, ServiceLB disabled, ufw active) is managed by Argo CD from
`github.com/oisis/iac-ovh`. Chart: `deploy/helm/witcher3-coop-relay`.

## Design

- `hostPort` UDP 40100 (CNI portmap, no SNAT): the player's source IP survives, which `--max-per-ip` needs.
  NodePort is impossible (k3s `--service-node-port-range 80-32767`); Traefik/Ingress is rejected (UDP through a
  proxy loses the client IP).
- A NetworkPolicy confines the pod (see `values.yaml`).
- Hardening mirrors `RELAY_HARDENING` (`tools/test/relay.sh`): read-only root fs, all caps dropped, uid 65534,
  64Mi memory limit; plus a 500m CPU limit so a flood cannot starve the shared node. `--pids-limit=16` has no pod
  field (kubelet `podPidsLimit`).
- Strategy `Recreate`: a second pod cannot bind the port, so a release has a few seconds of downtime.
- The image tag defaults to the chart's `appVersion`, which equals `VERSION`.

## Release

1. Bump `VERSION` and `deploy/helm/witcher3-coop-relay/Chart.yaml` (`version` and `appVersion`, same value); merge to `main`.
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
- NetworkPolicy (on by default): ingress only UDP 40100, egress only UDP to public addresses. Set
  `networkPolicy.nodeIP` (node's public IP) in the environment values.

## Verify

```bash
ssh oisis-ovh kubectl -n witcher3-coop get pods,deploy
ssh oisis-ovh kubectl -n witcher3-coop logs deploy/witcher3-coop-relay      # expect a "listening" line
```

From outside: a real client with `witcher3-coop.ini` pointing at `<public IPv4>:40100`; the relay log's member line
must show the PC's address, not the node's or a gateway. (`nc -u -z` is inconclusive for UDP; `out/fakeclient` talks to
127.0.0.1 only, so it proves the port mapping on the host, not the firewall.)

## Rollback

Revert the `iac-ovh` commit (chart + `chart_version`) and let Argo CD sync, or in the Argo CD UI roll back the
Application. The previous image tag stays in ghcr. Players need the matching mod version, so a rollback of the relay
means the mod version of that release.
