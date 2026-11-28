#!/bin/sh
set -eu
hash=@hash@
program=@program@
offset=@offset@
offset=${offset#"${offset%%[!0]*}"}
self=$0
case $self in
*/*) ;;
*) self=$(command -v -- "$self") ;;
esac
case $self in
/*) ;;
*) self=$PWD/$self ;;
esac
base=${XDG_CACHE_HOME:-$HOME/Library/Caches}/island
directory=$base/$hash
if [ ! -d "$directory" ]; then
  mkdir -p "$base"
  staging=$(mktemp -d "$base/.$hash.XXXXXX")
  tail -c +"$offset" "$self" | tar -xJf - -C "$staging"
  if [ ! -x "$staging/bin/$program" ]; then
    rm -rf "$staging"
    echo "$self: the bundle did not unpack" >&2
    exit 1
  fi
  chmod 755 "$staging"
  if ! mv "$staging" "$directory" 2>/dev/null || [ -d "$directory/${staging##*/}" ]; then
    rm -rf "$staging" "$directory/${staging##*/}"
  fi
fi
ISLAND_BUNDLE=$self
OPENSSL_CONF=/dev/null
LC_ALL=C
export ISLAND_BUNDLE OPENSSL_CONF LC_ALL
unset DYLD_LIBRARY_PATH DYLD_INSERT_LIBRARIES
exec "$directory/bin/$program" "$@"
