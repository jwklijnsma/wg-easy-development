# Nightly image of the newest upstream wg-easy (https://github.com/wg-easy/wg-easy).
# The source is cloned at build time; the build steps follow upstream's own
# Dockerfile (wg-easy v15: Nuxt app built with pnpm, AmneziaWG tools, libsql).
ARG NODE_IMAGE=docker.io/library/node:lithium-alpine

# --- Upstream source ---------------------------------------------------------
FROM docker.io/alpine/git:latest AS source
# Branch or tag of wg-easy/wg-easy to build (default: upstream's default branch)
ARG WG_EASY_REF=master
WORKDIR /
RUN git clone --depth 1 --branch "${WG_EASY_REF}" https://github.com/wg-easy/wg-easy.git /wg-easy

# --- Build Web UI and AmneziaWG ----------------------------------------------
FROM ${NODE_IMAGE} AS build
LABEL maintainer="janwiebe@janwiebe.eu"
WORKDIR /app

# pnpm via corepack
RUN npm install --global corepack@latest && corepack enable pnpm

# Install dependencies first (better layer caching), then build the UI
COPY --from=source /wg-easy/src/package.json /wg-easy/src/pnpm-lock.yaml /wg-easy/src/pnpm-workspace.yaml ./
RUN pnpm install
COPY --from=source /wg-easy/src ./
RUN pnpm build

# renovate: datasource=github-releases depName=amnezia-vpn/amneziawg-tools
ARG AWGTOOLS_BRANCH=v3.1.20260812
# renovate: datasource=github-tags depName=amnezia-vpn/amneziawg-go
ARG AWGGO_BRANCH=v3.1.20261116

RUN apk add --no-cache linux-headers build-base go git && \
    git clone --depth 1 --branch ${AWGTOOLS_BRANCH} https://github.com/amnezia-vpn/amneziawg-tools.git && \
    git clone --depth 1 --branch ${AWGGO_BRANCH} https://github.com/amnezia-vpn/amneziawg-go && \
    cd amneziawg-go && make && \
    cd ../amneziawg-tools/src && make && \
    sed -i 's|\[\[ $proto == -4 \]\] && cmd sysctl -q net\.ipv4\.conf\.all\.src_valid_mark=1|[[ $proto == -4 ]] \&\& [[ $(sysctl -n net.ipv4.conf.all.src_valid_mark) != 1 ]] \&\& cmd sysctl -q net.ipv4.conf.all.src_valid_mark=1|' ./wg-quick/linux.bash

# --- libsql (https://github.com/nitrojs/nitro/issues/3328) -------------------
FROM ${NODE_IMAGE} AS build-libsql
WORKDIR /app
RUN npm install --no-save --omit=dev libsql

# --- Runtime -------------------------------------------------------------------
FROM ${NODE_IMAGE}
LABEL maintainer="janwiebe@janwiebe.eu"
WORKDIR /app

HEALTHCHECK --interval=1m --timeout=5s --retries=3 CMD /usr/bin/wg show "${WG_INTERFACE:-wg0}" public-key >/dev/null 2>&1 || /usr/bin/awg show "${WG_INTERFACE:-wg0}" public-key >/dev/null

COPY --from=build /app/.output /app
COPY --from=build /app/server/database/migrations /app/server/database/migrations
COPY --from=build-libsql /app/node_modules /app/server/node_modules

# CLI and AmneziaWG
COPY --from=build /app/cli/cli.sh /usr/local/bin/cli
COPY --from=build /app/amneziawg-go/amneziawg-go /usr/bin/amneziawg-go
COPY --from=build /app/amneziawg-tools/src/wg /usr/bin/awg
COPY --from=build /app/amneziawg-tools/src/wg-quick/linux.bash /usr/bin/awg-quick
COPY --from=source /wg-easy/docker/iptables-backend.sh /usr/local/bin/iptables-backend
RUN chmod +x /usr/local/bin/cli /usr/bin/amneziawg-go /usr/bin/awg /usr/bin/awg-quick /usr/local/bin/iptables-backend

RUN apk add --no-cache \
    dpkg \
    dumb-init \
    iptables \
    ip6tables \
    nftables \
    kmod \
    iptables-legacy \
    wireguard-go \
    wireguard-tools

RUN mkdir -p /etc/amnezia && ln -s /etc/wireguard /etc/amnezia/amneziawg

# iptables-legacy by default, iptables-nft as fallback (chosen by iptables-backend)
RUN update-alternatives --install /usr/sbin/iptables iptables /usr/sbin/iptables-legacy 10 --slave /usr/sbin/iptables-restore iptables-restore /usr/sbin/iptables-legacy-restore --slave /usr/sbin/iptables-save iptables-save /usr/sbin/iptables-legacy-save && \
    update-alternatives --install /usr/sbin/ip6tables ip6tables /usr/sbin/ip6tables-legacy 10 --slave /usr/sbin/ip6tables-restore ip6tables-restore /usr/sbin/ip6tables-legacy-restore --slave /usr/sbin/ip6tables-save ip6tables-save /usr/sbin/ip6tables-legacy-save && \
    update-alternatives --install /usr/sbin/iptables iptables /usr/sbin/iptables-nft 5 --slave /usr/sbin/iptables-restore iptables-restore /usr/sbin/iptables-nft-restore --slave /usr/sbin/iptables-save iptables-save /usr/sbin/iptables-nft-save && \
    update-alternatives --install /usr/sbin/ip6tables ip6tables /usr/sbin/ip6tables-nft 5 --slave /usr/sbin/ip6tables-restore ip6tables-restore /usr/sbin/ip6tables-nft-restore --slave /usr/sbin/ip6tables-save ip6tables-save /usr/sbin/ip6tables-nft-save

ENV DEBUG=Server,WireGuard,Database,CMD,Firewall
ENV PORT=51821
ENV HOST=0.0.0.0
ENV INSECURE=false
ENV INIT_ENABLED=false
ENV DISABLE_IPV6=false

EXPOSE 51820/udp
EXPOSE 51821/tcp

LABEL org.opencontainers.image.source=https://github.com/jwklijnsma/wg-easy-development

CMD ["/usr/bin/dumb-init", "iptables-backend", "node", "server/index.mjs"]
