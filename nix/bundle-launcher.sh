#!/bin/sh
set -eu
hash=@hash@
program=@program@
offset=@offset@
self=$0
case $self in
*/*) ;;
*) self=$(command -v -- "$self") ;;
esac
case $self in
/*) ;;
*) self=$PWD/$self ;;
esac
directory=/var/lib/island/runtime/$hash
if [ ! -d "$directory" ]; then
  if [ "$(id -u)" = 0 ]; then
    base=/var/lib/island/runtime
  else
    base=${XDG_CACHE_HOME:-$HOME/.cache}/island
  fi
  directory=$base/$hash
  if [ ! -d "$directory" ]; then
    mkdir -p "$base"
    staging=$(mktemp -d "$base/.$hash.XXXXXX")
    tail -c +"$offset" "$self" | xz -dc | tar -xf - -C "$staging"
    chmod 755 "$staging"
    if ! mv "$staging" "$directory" 2>/dev/null || [ -d "$directory/${staging##*/}" ]; then
      rm -rf "$staging" "$directory/${staging##*/}"
    fi
  fi
fi
ISLAND_BUNDLE=$self
OPENSSL_CONF=/dev/null
OPENSSL_MODULES=$directory/lib/ossl-modules
OPENSSL_ENGINES=$directory/lib/engines
LC_ALL=C
export ISLAND_BUNDLE OPENSSL_CONF OPENSSL_MODULES OPENSSL_ENGINES LC_ALL
unset LOCALE_ARCHIVE LOCPATH GCONV_PATH LD_LIBRARY_PATH LD_PRELOAD
exec "$directory/lib/@loader@" --library-path "$directory/lib" "$directory/bin/$program" "$@"
