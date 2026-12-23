#!/bin/sh
# tests/emacs.sh -- check the Emacs side: start SLIME the way bin/clrust-emacs
# does, run the clrust.el commands on examples/demo.rs, check what they report.
# Needs the packages installed (run bin/clrust-emacs once first).

here="$(cd "$(dirname "$0")/.." && pwd)"
EMACS="${CLRUST_EMACS:-emacs}"

if ! ls "$here/emacs/elpa" 2>/dev/null | grep -q '^slime-'; then
  echo "tests/emacs.sh: SLIME is not installed yet -- run bin/clrust-emacs once" >&2
  exit 1
fi

exec "$EMACS" --batch --init-directory="$here/emacs" \
  -l "$here/emacs/init.el" -l "$here/tests/emacs-test.el" 2>"${TMPDIR:-/tmp}/clrust-emacs-test.log"
