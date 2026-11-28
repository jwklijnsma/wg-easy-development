# wg-easy-development

**A nightly image of the newest upstream [wg-easy](https://github.com/wg-easy/wg-easy)**.
The [Dockerfile](https://github.com/jwklijnsma/wg-easy-development/blob/main/Dockerfile) clones
`wg-easy/wg-easy` at build time, so every build has upstream's latest code; it is published
as `ghcr.io/jwklijnsma/wg-easy-development`.

!!! warning "Development builds"
    This follows upstream's default branch, untested. For a stable setup use
    [wg-easy](https://jwklijnsma.github.io/wg-easy/), which has its own tests.

## Run it

```bash
docker run -d --name wg-easy-dev \
  -v ~/.wg-easy-dev:/etc/wireguard \
  -v /lib/modules:/lib/modules:ro \
  -p 51820:51820/udp -p 51821:51821/tcp \
  --cap-add NET_ADMIN --cap-add SYS_MODULE \
  --sysctl net.ipv4.conf.all.src_valid_mark=1 --sysctl net.ipv4.ip_forward=1 \
  ghcr.io/jwklijnsma/wg-easy-development:nightly
```

Open `http://<host>:51821` and finish the setup wizard (admin user, host, port).
Upstream v15 no longer uses `WG_HOST`/`PASSWORD`; settings live in the web UI. Optional
environment variables are `PORT`, `HOST`, `INSECURE` (set `true` to allow plain HTTP),
`DISABLE_IPV6` and the `INIT_*` unattended-setup variables; see the
[wg-easy docs](https://wg-easy.github.io/wg-easy/latest/) for details.
Upstream may change them — check its changelog when a build behaves differently.

## How the image is built

| Stage | |
|---|---|
| `alpine/git` | `git clone --depth 1 https://github.com/wg-easy/wg-easy` (build arg `WG_EASY_REF`, default `master`) |
| `node:lithium-alpine` (build) | `pnpm install` + `pnpm build` of the Nuxt UI; builds `amneziawg-go` and `amneziawg-tools` |
| `node:lithium-alpine` (runtime) | Built UI, libsql, WireGuard/AmneziaWG tools, `iptables`, `dumb-init`; runs `node server/index.mjs` |

The build steps follow upstream's own `Dockerfile`. To build a release instead of the
default branch: `docker build --build-arg WG_EASY_REF=v15.5.0 .`

| When | Tag |
|---|---|
| Every night (09:37 UTC) | `nightly` |
| Push to `main` | `main` |
| You push a tag `vX.Y.Z` | `vX.Y.Z` |

Images are signed with cosign (keyless).
