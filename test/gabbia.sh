#!/bin/zsh
# Verifica l'isolamento: la sonda deve poter fare tutto senza gabbia e niente (tranne scrivere in run/) con la gabbia.
set -e
cd "${0:A:h}"
J=$(mktemp -d); J=${J:A}; mkdir $J/sdk $J/run
nc -lk 127.0.0.1 5999 >/dev/null & N=$!
trap 'kill $N; rm -rf $J' EXIT
clang -o $J/sdk/probe probe.c; sleep .3
echo "senza gabbia, permessi: $($J/sdk/probe $HOME $J/run 2>/dev/null | grep -c permesso)/21"
for r in emulator adb; do
  out=$(sandbox-exec -D ROOT=$J -D ROLE=$r -D IMAGES=$J/sdk -f ../gabbia.sb $J/sdk/probe $HOME $J/run 2>/dev/null)
  [[ $(grep -c '^OK' <<<$out) == 21 ]] && echo "ruolo $r: 21/21 ok" || { echo "ruolo $r: ISOLAMENTO ROTTO"; grep FAIL <<<$out; exit 1 }
done
