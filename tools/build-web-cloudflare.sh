#!/usr/bin/env bash
# Compila o painel web no Cloudflare Pages (que não traz o Flutter instalado).
# Configuração do projeto: comando `bash tools/build-web-cloudflare.sh`, saída `app/build/web`.
# Variáveis: SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY (públicas) e, no ambiente de testes, NOINDEX=1.
set -euo pipefail

# Ao mudar a versão, mude também .github/workflows/ci.yml e o hash publicado pelo Flutter.
FLUTTER_VERSION=3.50.4
FLUTTER_SHA256=42e2c5ae1fb14b1653570b17d5f7b30d11cc3fb412d03e695ef8150bb8abf468

: "${SUPABASE_URL:?defina SUPABASE_URL}"
: "${SUPABASE_PUBLISHABLE_KEY:?defina SUPABASE_PUBLISHABLE_KEY}"
case "$SUPABASE_PUBLISHABLE_KEY" in
  sb_publishable_*) ;;
  *) echo 'SUPABASE_PUBLISHABLE_KEY precisa começar com sb_publishable_.' >&2; exit 1 ;;
esac

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

echo "Baixando o Flutter $FLUTTER_VERSION"
curl -fsSL --retry 3 -o "$work/flutter.tar.xz" \
  "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz"
echo "$FLUTTER_SHA256  $work/flutter.tar.xz" | sha256sum -c -
tar -xJf "$work/flutter.tar.xz" -C "$work"
rm "$work/flutter.tar.xz"
export PATH="$work/flutter/bin:$PATH"
git config --global --add safe.directory "$work/flutter"

cd "$root/app"
flutter --disable-analytics >/dev/null
flutter pub get --enforce-lockfile
flutter build web --release --no-web-resources-cdn --no-wasm-dry-run \
  --dart-define=SUPABASE_URL="$SUPABASE_URL" \
  --dart-define=SUPABASE_PUBLISHABLE_KEY="$SUPABASE_PUBLISHABLE_KEY"

# Ambiente de testes fora dos buscadores. O arquivo tem um único bloco, `/*`.
if [ "${NOINDEX:-}" = 1 ]; then
  printf '  X-Robots-Tag: noindex, nofollow\n' >> build/web/_headers
fi
