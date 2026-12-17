# VPN-HUB server image: vpnhub control plane + sing-box core.
# Build from the repository root:
#   docker build -f server/docker/Dockerfile -t vpn-hub server
ARG GO_VERSION=1.26

FROM --platform=$BUILDPLATFORM golang:${GO_VERSION}-alpine AS singbox
ARG TARGETOS TARGETARCH TARGETVARIANT
ARG SING_BOX_VERSION=v1.14.9
ARG GOPROXY=https://proxy.golang.org,direct
ENV CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH GOPROXY=$GOPROXY
RUN set -ex; \
    if [ "$TARGETARCH" = "arm" ]; then export GOARM="${TARGETVARIANT#v}"; fi; \
    go install -trimpath \
      -tags "with_gvisor,with_quic,with_wireguard,with_utls,with_clash_api,with_openvpn,with_acme,badlinkname,tfogo_checklinkname0" \
      -ldflags "-X github.com/sagernet/sing-box/constant.Version=${SING_BOX_VERSION#v} -X runtime.godebugDefault=multipathtcp=0,tlssha1=1 -checklinkname=0 -s -w -buildid=" \
      github.com/sagernet/sing-box/cmd/sing-box@${SING_BOX_VERSION}; \
    mkdir -p /out; \
    if [ -f /go/bin/sing-box ]; then cp /go/bin/sing-box /out/; else cp /go/bin/${GOOS}_${GOARCH}/sing-box /out/; fi

FROM --platform=$BUILDPLATFORM golang:${GO_VERSION}-alpine AS hub
ARG TARGETOS TARGETARCH TARGETVARIANT
ARG VERSION=dev
ARG GOPROXY=https://proxy.golang.org,direct
ENV CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH GOPROXY=$GOPROXY
WORKDIR /src
COPY hub/go.mod hub/go.sum ./
RUN go mod download
COPY hub/ .
RUN set -ex; \
    if [ "$TARGETARCH" = "arm" ]; then export GOARM="${TARGETVARIANT#v}"; fi; \
    go build -trimpath -ldflags "-s -w -X main.version=${VERSION}" -o /out/vpnhub ./cmd/vpnhub

FROM alpine:3.22
RUN apk add --no-cache ca-certificates tzdata nftables iptables ip6tables curl
COPY --from=singbox /out/sing-box /usr/local/bin/sing-box
COPY --from=hub /out/vpnhub /usr/local/bin/vpnhub
COPY docker/entrypoint.sh /usr/local/bin/vpnhub-entrypoint
RUN chmod +x /usr/local/bin/vpnhub-entrypoint
ENV VPNHUB_DIR=/etc/vpnhub
VOLUME /etc/vpnhub
ENTRYPOINT ["vpnhub-entrypoint"]
CMD ["serve"]
