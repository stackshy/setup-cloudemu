#!/usr/bin/env bash
# Downloads a cloudemu release, checks it, starts it in the background and
# points the following steps at it.
set -euo pipefail

releases=https://github.com/stackshy/cloudemu/releases

fail() {
  echo "::error title=setup-cloudemu::$*"
  exit 1
}

fetch() { curl -fsSL --retry 4 --retry-connrefused --connect-timeout 10 "$@"; }

case "$(uname -s)" in
  Linux) os=linux ;;
  Darwin) os=darwin ;;
  *) fail "this action runs on Linux and macOS runners, not $(uname -s)" ;;
esac

case "$(uname -m)" in
  x86_64 | amd64) arch=amd64 ;;
  aarch64 | arm64) arch=arm64 ;;
  *) fail "no cloudemu build for $(uname -m)" ;;
esac

# The redirect of /releases/latest names the tag. The GitHub API would too, but
# it is rate limited and shared runners hit that limit.
version=$INPUT_VERSION
if [ "$version" = latest ]; then
  version=$(fetch -o /dev/null -w '%{url_effective}' "$releases/latest") || fail "could not look up the latest release"
  version=${version##*/}
fi
version=v${version#v}
[[ $version =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] || fail "\"$INPUT_VERSION\" is not a release, use latest or a version like v2.16.0"

dir=${RUNNER_TEMP:-/tmp}/setup-cloudemu
mkdir -p "$dir/bin"

archive=cloudemu_${version#v}_${os}_${arch}.tar.gz
fetch -o "$dir/$archive" "$releases/download/$version/$archive" || fail "could not download $archive from $version"
fetch -o "$dir/checksums.txt" "$releases/download/$version/checksums.txt" || fail "could not download the checksums of $version"

want=$(awk -v f="$archive" '$2 == f { print $1 }' "$dir/checksums.txt")
if command -v sha256sum >/dev/null; then
  got=$(sha256sum "$dir/$archive")
else
  got=$(shasum -a 256 "$dir/$archive")
fi
[ -n "$want" ] && [ "$want" = "${got%% *}" ] || fail "checksum of $archive does not match the release"

tar -xzf "$dir/$archive" -C "$dir/bin" cloudemu
rm "$dir/$archive"
echo "$dir/bin" >>"$GITHUB_PATH"
cloudemu=$dir/bin/cloudemu

# Azure clients insist on HTTPS, so make a certificate that later steps can trust.
tls=()
if [[ ,$INPUT_PROVIDERS, == *,azure,* ]]; then
  cat >"$dir/openssl.cnf" <<'CNF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = cloudemu
[ext]
subjectAltName = DNS:localhost, IP:127.0.0.1
basicConstraints = critical, CA:TRUE
CNF
  (umask 077 && openssl req -x509 -newkey rsa:2048 -nodes -days 30 -config "$dir/openssl.cnf" \
    -keyout "$dir/key.pem" -out "$dir/cert.pem" 2>"$dir/openssl.log") || fail "openssl: $(tail -1 "$dir/openssl.log")"
  tls=(--tls-cert "$dir/cert.pem" --tls-key "$dir/key.pem")
fi

# A self-hosted runner can still have one from an earlier job.
"$cloudemu" stop >/dev/null 2>&1 || true

read -r -a args <<<"$INPUT_ARGS"
if ! "$cloudemu" start --providers "$INPUT_PROVIDERS" ${tls[@]+"${tls[@]}"} ${args[@]+"${args[@]}"}; then
  "$cloudemu" logs || true
  fail "cloudemu $version did not start, its log is above"
fi

endpoint() { sed -n "s/.*\"$1\": *\"\([^\"]*\)\".*/\1/p" "$HOME/.cloudemu/endpoints.json"; }

aws=$(endpoint aws)
azure=$(endpoint azure)
{
  echo "version=$version"
  echo "aws-endpoint=$aws"
  echo "azure-endpoint=$azure"
  echo "gcp-endpoint=$(endpoint gcp)"
  echo "oci-endpoint=$(endpoint oci)"
  echo "kubernetes-endpoint=$(endpoint kubernetes)"
  [ -z "$azure" ] || echo "ca-cert=$dir/cert.pem"
} >>"$GITHUB_OUTPUT"

[ "$INPUT_CONFIGURE_ENV" = true ] || exit 0

if [ -n "$aws" ]; then
  {
    echo "AWS_ENDPOINT_URL=$aws"
    # S3 Control puts the account id in front of the host. That needs a name,
    # because 000000000000.127.0.0.1 is not one.
    echo "AWS_ENDPOINT_URL_S3_CONTROL=${aws/127.0.0.1/localhost}"
    echo "AWS_ACCESS_KEY_ID=test"
    echo "AWS_SECRET_ACCESS_KEY=test"
    echo "AWS_REGION=${AWS_REGION:-us-east-1}"
    echo "AWS_DEFAULT_REGION=${AWS_REGION:-us-east-1}"
  } >>"$GITHUB_ENV"
fi

if [ -n "$azure" ]; then
  # Keep the public CAs in the bundle, or every other HTTPS call would fail.
  system=${SSL_CERT_FILE:-}
  for f in /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt /etc/ssl/cert.pem; do
    [ -n "$system" ] || [ ! -f "$f" ] || system=$f
  done
  [ -n "$system" ] || fail "found no system CA bundle, set configure-env to false and trust the ca-cert output yourself"
  cat "$system" "$dir/cert.pem" >"$dir/ca-bundle.pem"
  {
    echo "SSL_CERT_FILE=$dir/ca-bundle.pem"
    echo "REQUESTS_CA_BUNDLE=$dir/ca-bundle.pem"
    echo "NODE_EXTRA_CA_CERTS=$dir/cert.pem"
    echo "ARM_METADATA_HOSTNAME=${azure#https://}"
    echo "ARM_SUBSCRIPTION_ID=00000000-0000-0000-0000-000000000000"
    echo "ARM_TENANT_ID=11111111-1111-1111-1111-111111111111"
    echo "ARM_CLIENT_ID=00000000-0000-0000-0000-000000000001"
    echo "ARM_CLIENT_SECRET=test"
    echo "ARM_RESOURCE_PROVIDER_REGISTRATIONS=none"
  } >>"$GITHUB_ENV"
fi
