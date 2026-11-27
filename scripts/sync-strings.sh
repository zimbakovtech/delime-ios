#!/bin/zsh
# Merge strings the compiler extracted during the last build into the String Catalog.
set -euo pipefail
cd "${0:A:h}/.."
DD="${DELIME_DD:-build/DerivedData}"
files=("${(@f)$(find "$DD/Build/Intermediates.noindex" -name '*.stringsdata' -path '*Delime.build*' 2>/dev/null)}")
[[ -n "${files[1]:-}" ]] || { echo "No .stringsdata found; build first."; exit 1; }
xcrun xcstringstool sync Delime/Resources/Localizable.xcstrings --stringsdata "${files[@]}"
echo "Synced ${#files[@]} stringsdata file(s)."
