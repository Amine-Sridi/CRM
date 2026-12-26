#!/usr/bin/env bash
# Télécharge dans .tools/bin les outils en ligne de commande, aux versions validées. Rien n'est installé sur le système.
source "$(dirname "$0")/lib.sh"
require curl tar

case $(uname -s) in
  Linux) os=linux; istio_os=linux ;;
  Darwin) os=darwin; istio_os=osx ;;
  *) die "Système non pris en charge. Sous Windows, utilisez WSL 2." ;;
esac
case $(uname -m) in
  x86_64) arch=amd64 ;;
  arm64 | aarch64) arch=arm64 ;;
  *) die "Architecture non prise en charge : $(uname -m)" ;;
esac

bin=$ROOT/.tools/bin
mkdir -p "$bin"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fetch() { info "$1"; curl -fsSL --retry 3 -o "$2" "$1"; }

step "Outils dans .tools/bin"
fetch "https://github.com/kubernetes-sigs/kind/releases/download/v$KIND_VERSION/kind-$os-$arch" "$bin/kind"
fetch "https://dl.k8s.io/release/v$KUBECTL_VERSION/bin/$os/$arch/kubectl" "$bin/kubectl"
fetch "https://get.helm.sh/helm-v$HELM_VERSION-$os-$arch.tar.gz" "$tmp/helm.tgz"
tar -xzf "$tmp/helm.tgz" -C "$tmp" && mv "$tmp/$os-$arch/helm" "$bin/helm"
fetch "https://github.com/istio/istio/releases/download/$ISTIO_VERSION/istioctl-$ISTIO_VERSION-$istio_os-$arch.tar.gz" "$tmp/istioctl.tgz"
tar -xzf "$tmp/istioctl.tgz" -C "$bin"
chmod +x "$bin"/*

"$bin/kind" version
"$bin/kubectl" version --client | head -1
"$bin/helm" version --short
"$bin/istioctl" version --remote=false
