# BUILD THE SERVER IMAGE
FROM ubuntu:26.04

LABEL org.opencontainers.image.title="Conan Exiles Enhanced Server" \
      org.opencontainers.image.description="Conan Exiles Enhanced dedicated server for Linux amd64" \
      org.opencontainers.image.source="https://github.com/porkmagus/conan-exiles-enhanced-server" \
      org.opencontainers.image.url="https://hamcult.com" \
      org.opencontainers.image.licenses="GPL-3.0" \
      org.opencontainers.image.base.name="docker.io/library/ubuntu:26.04"

ARG WINE=false

ENV LANG=C.UTF-8 LC_ALL=C.UTF-8 PYTHONIOENCODING=utf-8

ENV DEBIAN_FRONTEND=noninteractive

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# The packages the image needs. Security updates come in their own layer further down.
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl \
    ca-certificates \
    unzip \
    procps \
    crudini \
    python3 \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# WineHQ stable for Ubuntu 26.04 (resolute). These packages are amd64-only WoW64
# builds that run 64- and 32-bit Windows code, so no i386 architecture is added.
# The pin is exact: an unavailable version fails the build instead of falling back.
ARG WINE_VERSION=11.0.0.0~resolute-1
# Public WineHQ signing-key fingerprint (not a secret); compared as a literal inside the Wine RUN below.
RUN if [ "$WINE" = "true" ]; then \
    case "$WINE_VERSION" in *rc*|*staging*|*devel*) echo "WINE_VERSION must be a stable release" >&2; exit 1 ;; esac && \
    apt-get update && apt-get install -y --no-install-recommends gnupg xvfb && \
    curl -fsSL --proto '=https' https://dl.winehq.org/wine-builds/winehq.key -o /tmp/winehq.key && \
    primaries="$(gpg --batch --show-keys --with-colons /tmp/winehq.key \
        | awk -F: '$1 == "pub" { want = 1; next } $1 == "fpr" && want { print $10; want = 0 }')" && \
    if [ "$primaries" != "D43F640145369C51D786DDEA76F1A20FF987672F" ]; then \
        echo "WineHQ key fingerprint mismatch: expected D43F640145369C51D786DDEA76F1A20FF987672F, got: $primaries" >&2; exit 1; \
    fi && \
    mkdir -p /etc/apt/keyrings && \
    gpg --batch --dearmor -o /etc/apt/keyrings/winehq-archive.key /tmp/winehq.key && \
    rm /tmp/winehq.key && \
    printf '%s\n' 'Types: deb' 'URIs: https://dl.winehq.org/wine-builds/ubuntu' 'Suites: resolute' \
        'Components: main' 'Architectures: amd64' 'Signed-By: /etc/apt/keyrings/winehq-archive.key' \
        > /etc/apt/sources.list.d/winehq.sources && \
    apt-get update --error-on=any && \
    apt-get install -y --no-install-recommends "wine-stable=$WINE_VERSION" "winehq-stable=$WINE_VERSION" && \
    test "$(dpkg-query -W -f='${Version}' winehq-stable)" = "$WINE_VERSION" && \
    test -z "$(dpkg --print-foreign-architectures)" && \
    apt-mark hold wine-stable winehq-stable > /dev/null && \
    apt-get clean && rm -rf /var/lib/apt/lists/* && \
    mkdir -p /tmp/.X11-unix && chmod 1777 /tmp/.X11-unix; \
    fi

# Download rcon-cli. The SHA-256 is the observed hash of this release file, whose MD5 equals
# the MD5 in upstream checksum.txt (the only checksum upstream publishes).
ARG RCON_CLI_VERSION=0.10.3
ARG RCON_CLI_SHA256=6962a641ebf9a5957bd0cda1b8acf3e34a23686ae709f6c6a14ac3898521a5cc
RUN curl -fsSL -o /tmp/rcon.tar.gz \
    "https://github.com/gorcon/rcon-cli/releases/download/v${RCON_CLI_VERSION}/rcon-${RCON_CLI_VERSION}-amd64_linux.tar.gz" && \
    echo "${RCON_CLI_SHA256}  /tmp/rcon.tar.gz" | sha256sum --check --strict && \
    tar -xzf /tmp/rcon.tar.gz --strip-components=1 -C /usr/local/bin "rcon-${RCON_CLI_VERSION}-amd64_linux/rcon" && \
    rm /tmp/rcon.tar.gz

# Download DepotDownloader. The linux-x64 release is a self-contained .NET
# single-file program, so no .NET runtime is installed. Upstream publishes no checksum:
# the SHA-256 is the observed hash of the release file (trust on first use).
ARG DEPOT_DOWNLOADER_VERSION=3.4.0
ARG DEPOT_DOWNLOADER_SHA256=a999dec66b4850fc961bd50366696d23c2d0fad7b18790e6a5647b2f19097a53
RUN curl -fsSL \
    "https://github.com/SteamRE/DepotDownloader/releases/download/DepotDownloader_${DEPOT_DOWNLOADER_VERSION}/DepotDownloader-linux-x64.zip" \
    -o /tmp/dd.zip && \
    echo "${DEPOT_DOWNLOADER_SHA256}  /tmp/dd.zip" | sha256sum --check --strict && \
    mkdir -p /depotdownloader && \
    unzip /tmp/dd.zip -d /depotdownloader && \
    chmod +x /depotdownloader/DepotDownloader && \
    rm /tmp/dd.zip

# Security updates newer than the base image. CI passes the current week, so its layer cache
# cannot hold them back for longer than that (a build argument is part of a layer's cache key).
# This layer comes after the large ones above, which a new week then does not rebuild: a weekly
# image changes here and below, so an update downloads this layer, not Wine again. Wine is held at
# its pinned version.
ARG OS_UPDATES_WEEK=
RUN apt-get update && apt-get upgrade -y && apt-get clean && rm -rf /var/lib/apt/lists/* && \
    if [ "$WINE" = "true" ]; then test "$(dpkg-query -W -f='${Version}' winehq-stable)" = "$WINE_VERSION"; fi

# Ubuntu images ship an "ubuntu" user with UID/GID 1000; remove it so steam gets 1000
RUN userdel --remove ubuntu && useradd -m -s /bin/bash steam

ENV HOME=/home/steam \
    WINE=${WINE} \
    PORT=7777 \
    QUERY_PORT=27015 \
    RCON_PORT=25575 \
    UPDATE_ON_START=true \
    MAX_PLAYERS=40 \
    SERVER_NAME="Conan Exiles Enhanced Server" \
    MODS="" \
    MAP="/Game/Maps/ConanSandbox/ConanSandbox" \
    MOD_UPDATE_RESTART=false \
    MOD_UPDATE_RESTART_WHEN_EMPTY=false \
    MOD_UPDATE_CHECK_SECONDS=60 \
    RESTART_WARNING_MINUTES=5 \
    RESTART_INTERVAL_HOURS=0

# Root runs these, so they live outside /home/steam, which belongs to the steam user.
COPY scripts/*.sh scripts/gamelog.py /usr/local/lib/conan-server/
COPY scripts/branding /branding

RUN mkdir -p /home/steam/server-files && \
    chmod +x /usr/local/lib/conan-server/*.sh

WORKDIR /usr/local/lib/conan-server

# Healthy once the server answers a Steam query on QUERY_PORT.
HEALTHCHECK --start-period=5m \
            CMD /usr/local/lib/conan-server/healthcheck.sh

# The commit the image is built from, shown in the startup banner. Last, so that only this layer changes.
ARG REVISION=local
RUN echo "$REVISION" > /etc/hamcult-revision

ENTRYPOINT ["/usr/local/lib/conan-server/init.sh"]
