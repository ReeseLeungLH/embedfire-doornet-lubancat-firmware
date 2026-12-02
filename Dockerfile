# DoorNet1 OpenWrt build container
# Ubuntu 24.04 + OpenWrt build dependencies. Source is NOT baked in: it is
# cloned at build time by scripts/build.sh. Mount ./build as a volume to keep
# the source tree (and ccache) persistent between container runs.
FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential clang flex bison g++ gawk gcc-multilib g++-multilib \
      gettext git libncurses5-dev libssl-dev python3 python3-setuptools \
      rsync unzip zlib1g-dev file wget ca-certificates patch \
      e2fsprogs dosfstools mtools \
      qemu-user-static binfmt-support \
      ccache \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /builder
COPY . /builder
RUN chmod +x /builder/scripts/*.sh

# Default: drop into the one-shot build (override with -v to keep state).
# Mount a persistent volume at /builder/build to reuse downloads/toolchain:
#   docker run --rm -it -v $PWD/build:/builder/build \
#     -e PROXY=http://host:port -e JOBS=8 doornet1-builder
ENV WORKDIR=/builder/build
ENV JOBS=4
CMD ["/builder/scripts/build.sh"]
