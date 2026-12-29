#!/bin/bash
# Builds the SQLCipher that awaaz.db.cipher links: the version the Swift app's GRDB carries, from its source, checked by SHA-256.
#   blood/scripts/build-sqlcipher.sh [work folder]
# On a Mac: a static library for arm64 over CommonCrypto, in store-cipher/vendor/lib.
# On Linux: a shared library over OpenSSL, for running the tests against this version in place of the distribution's:
#   LD_PRELOAD=<store-cipher/vendor/lib/libsqlcipher.so> blood test store/
set -euo pipefail

version=4.7.0
sha256=59528b5536393772273908edd05f7d66b977cd4226c292aa8bf9fdbc4fb404d9
url="https://github.com/sqlcipher/sqlcipher/archive/refs/tags/v$version.tar.gz"
# The first macOS that Awaaz runs on, as Package.swift says.
minimum=27.0
if [ "$(uname)" = Darwin ] && [ "$(sw_vers -productVersion | cut -d. -f1)" -lt 27 ]; then minimum="$(sw_vers -productVersion | cut -d. -f1).0"; fi

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="$here/store-cipher/vendor/lib"
if [ $# -ge 1 ]; then
    mkdir -p "$1"
    work="$(cd "$1" && pwd)"
else
    work="$(mktemp -d)"
    trap 'rm -rf "$work"' EXIT
fi

archive="$work/sqlcipher-$version.tar.gz"
[ -f "$archive" ] || curl --fail --silent --show-error --location --output "$archive" "$url"
if command -v sha256sum >/dev/null; then found="$(sha256sum "$archive")"; else found="$(shasum -a 256 "$archive")"; fi
if [ "${found%% *}" != "$sha256" ]; then
    echo "sqlcipher $version: the archive's SHA-256 is ${found%% *}, not $sha256" >&2
    exit 1
fi

source="$work/source"
rm -rf "$source"
mkdir -p "$source" "$out"
tar -xzf "$archive" -C "$source" --strip-components 1

flags=(
    -O2 -DNDEBUG -DSQLITE_HAS_CODEC -DSQLITE_THREADSAFE=1 -DSQLITE_TEMP_STORE=2
    -DSQLITE_EXTRA_INIT=sqlcipher_extra_init -DSQLITE_EXTRA_SHUTDOWN=sqlcipher_extra_shutdown
    -DSQLITE_MAX_VARIABLE_NUMBER=99999 -DHAVE_STDINT_H -DHAVE_USLEEP=1
)
# The one file the library is built from; the Tcl that writes it comes with the source.
(cd "$source" && ./configure --with-tempstore=yes --disable-tcl --disable-readline CFLAGS="${flags[*]}" >configure.log 2>&1 \
    && make sqlite3.c >make.log 2>&1) || { tail -20 "$source"/configure.log "$source"/make.log >&2; exit 1; }

if [ "$(uname)" = Darwin ]; then
    xcrun clang -arch arm64 "-mmacosx-version-min=$minimum" "${flags[@]}" -DSQLCIPHER_CRYPTO_CC -c "$source/sqlite3.c" -o "$work/sqlite3.o"
    rm -f "$out/libsqlcipher.a"
    xcrun libtool -static -o "$out/libsqlcipher.a" "$work/sqlite3.o"
    echo "$out/libsqlcipher.a"
else
    cc -fPIC -shared "${flags[@]}" -DSQLCIPHER_CRYPTO_OPENSSL "$source/sqlite3.c" -o "$out/libsqlcipher.so" -lcrypto -lpthread -ldl -lm
    echo "$out/libsqlcipher.so"
fi
