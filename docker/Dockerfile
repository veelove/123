FROM alpine:3.22 AS build
ARG QEMU_VERSION=11.1.4

RUN apk add --no-cache \
    build-base linux-headers pkgconf \
    glib-dev glib-static \
    pcre2-dev pcre2-static \
    gettext-dev gettext-static \
    zlib-dev zlib-static libffi-dev \
    python3 py3-pip perl bash curl tar xz ninja meson

WORKDIR /src
RUN curl -fsSL "https://download.qemu.org/qemu-${QEMU_VERSION}.tar.xz" -o qemu.tar.xz \
 && tar -xJf qemu.tar.xz \
 && mv "qemu-${QEMU_VERSION}" qemu

WORKDIR /src/qemu
# Only the guest agent is built, fully static so it runs on any DSM glibc.
RUN ./configure \
        --static \
        --disable-system \
        --disable-user \
        --disable-docs \
        --disable-werror \
        --enable-guest-agent \
 && make -j"$(nproc)" qemu-ga \
 && strip build/qga/qemu-ga

FROM scratch
COPY --from=build /src/qemu/build/qga/qemu-ga /qemu-ga
COPY --from=build /src/qemu/COPYING /qemu-ga.COPYING
