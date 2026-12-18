#!/bin/bash
# Fabrique build/Ambre.zip, signé avec le certificat « Claude Feu ».
set -euo pipefail
cd "$(dirname "$0")/.."

identities=$(security find-identity -v -p codesigning || true)
if ! grep -q '"Claude Feu"' <<<"$identities"; then
  echo "Certificat « Claude Feu » introuvable dans le trousseau." >&2
  echo "Crée-le d'abord : voir la section « Créer le certificat » du README." >&2
  exit 1
fi

# Un build ad hoc laissé là (tests avec CODE_SIGN_IDENTITY=-) casserait la signature de l'archive.
rm -rf build/DerivedData
swift test --package-path Packages/AmbreKit
xcodebuild test -project Ambre.xcodeproj -scheme Ambre -derivedDataPath build/DerivedData

rm -rf build/Ambre.xcarchive
xcodebuild archive -project Ambre.xcodeproj -scheme Ambre \
  -configuration Release -archivePath build/Ambre.xcarchive

app="build/Ambre.xcarchive/Products/Applications/Ambre.app"
codesign --verify --deep --strict "$app"
appex="$app/Contents/PlugIns/AmbreWidget.appex"
codesign --verify --strict "$appex"
codesign -d --entitlements - "$appex" 2>/dev/null | grep -q "home-relative-path.read-only" \
  || { echo "Le widget n'a pas son droit de lecture." >&2; exit 1; }
rm -f build/Ambre.zip
ditto -c -k --keepParent "$app" build/Ambre.zip

echo "Prêt : $PWD/build/Ambre.zip"
