#!/usr/bin/env bash
# Gera um .ipa NÃO assinado do Cachy Remote.
#
# Requer macOS + Xcode. No Linux use o GitHub Actions (workflow build-ipa.yml).
# O SideStore re-assina o .ipa com o seu Apple ID na instalação.

set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

REBUILD_WEB=0
for arg in "$@"; do
    case "$arg" in
        --web|--rebuild-web) REBUILD_WEB=1 ;;
        -h|--help)
            cat <<'EOF'
Uso: ./build.sh [--web]

  --web   reconstrói o bundle do noVNC (npm ci + npm run build) antes de compilar.
EOF
            exit 0
            ;;
        *) echo "Opção desconhecida: $arg" >&2; exit 1 ;;
    esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
    cat <<'EOF' >&2
Este script precisa de macOS com Xcode instalado.

No Linux, envie o projeto para o GitHub e rode o workflow "Build unsigned IPA"
(Actions → Artifacts → CachyRemote-unsigned-ipa).
EOF
    exit 1
fi

for tool in xcodebuild xcrun zip; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "Faltando: $tool (instale as Command Line Tools: xcode-select --install)" >&2
        exit 1
    fi
done

if ! command -v xcodegen >/dev/null 2>&1; then
    echo "xcodegen não encontrado."
    if command -v brew >/dev/null 2>&1; then
        echo "Instalando com Homebrew…"
        brew install xcodegen
    else
        echo "Instale com: brew install xcodegen" >&2
        exit 1
    fi
fi

if [[ ! -f App/Resources/web/index.html ]]; then
    echo "index.html do noVNC não existe; construindo o bundle Web…"
    REBUILD_WEB=1
fi

if [[ $REBUILD_WEB -eq 1 ]]; then
    if ! command -v npm >/dev/null 2>&1; then
        echo "npm não encontrado; instale Node.js para reconstruir o bundle Web." >&2
        exit 1
    fi
    echo "==> Construindo bundle do noVNC"
    (
        cd web
        if [[ -f package-lock.json ]]; then npm ci; else npm install; fi
        npm run build
    )
fi

echo "==> Gerando projeto Xcode"
xcodegen generate --spec project.yml

rm -rf build dist
mkdir -p dist

echo "==> Compilando (Release, iphoneos, sem assinatura)"
xcodebuild build \
    -project CachyRemote.xcodeproj \
    -scheme CachyRemote \
    -configuration Release \
    -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -derivedDataPath build \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    DEVELOPMENT_TEAM="" \
    | tee build.log | tail -n 25

APP_PATH="$(find build/Build/Products/Release-iphoneos -maxdepth 1 -name '*.app' -print -quit)"
if [[ -z "$APP_PATH" ]]; then
    echo "Não encontrei o .app compilado. Veja build.log." >&2
    exit 1
fi

echo "==> Empacotando .ipa"
mkdir -p dist/Payload
cp -R "$APP_PATH" dist/Payload/
(
    cd dist
    zip -qry "CachyRemote-unsigned.ipa" Payload
)

SIZE="$(du -h dist/CachyRemote-unsigned.ipa | cut -f1)"
echo ""
echo "Pronto: dist/CachyRemote-unsigned.ipa ($SIZE)"
echo "Instale com o SideStore. Se ele reclamar de assinatura, use Refresh e tente de novo."
