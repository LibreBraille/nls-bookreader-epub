#!/bin/sh
# Exercise the control script's patch path on synthetic libraries (the repo ships
# no firmware bytes). Checks: a good table patches all three copies to the
# expected hashes; a library that is not the stock file stops everything, with no
# copy left behind; `check` accepts the stock set and rejects an unknown one; the
# shipped tables are well formed.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
ctl=$here/data/opt/bin/nls-bookreader-epub
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
sha() { sha256sum "$1" | cut -d' ' -f1; }

mkdir -p "$work/lib" "$work/pkg/patches"
echo 'FAKE_eReader    9.9.9_build1' > "$work/sw-versions"

# make a fake library: filler, then the literal at a known offset, then filler
mklib() { # name offset literal
    { head -c "$2" /dev/zero | tr '\0' 'x'; printf '\000%s\000' "$3"; head -c 64 /dev/zero | tr '\0' 'y'; } > "$work/lib/$1"
}
mklib libContentReader.so 99 '.epubnls'
mklib libhwcommon.so 199 '.epubnls/'
printf '\000.epubnls\000' >> "$work/lib/libhwcommon.so"
mklib libBreadCommon.so 299 '.pdf|.epubnls'

# expected results, made independently of the script
cp "$work/lib/libContentReader.so" "$work/e1"; printf '.epub\000\000\000\000' | dd of="$work/e1" bs=1 seek=100 conv=notrunc 2>/dev/null
cp "$work/lib/libhwcommon.so" "$work/e2"
printf '.epub/\000\000\000\000' | dd of="$work/e2" bs=1 seek=200 conv=notrunc 2>/dev/null
o2=$(( $(wc -c < "$work/lib/libhwcommon.so") - 9 ))
printf '.epub\000\000\000\000' | dd of="$work/e2" bs=1 seek=$o2 conv=notrunc 2>/dev/null
cp "$work/lib/libBreadCommon.so" "$work/e3"; printf '.epub\000\000\000\000' | dd of="$work/e3" bs=1 seek=305 conv=notrunc 2>/dev/null
grep -q epubnls "$work/e1" "$work/e2" "$work/e3" && fail 'expected files still contain epubnls'

cat > "$work/pkg/patches/FAKE_eReader_9.9.9_build1" <<EOF
# test table
lib  libContentReader.so $(sha "$work/lib/libContentReader.so") $(sha "$work/e1")
edit libContentReader.so 100 .epub\\000\\000\\000\\000
lib  libhwcommon.so $(sha "$work/lib/libhwcommon.so") $(sha "$work/e2")
edit libhwcommon.so 0x$(printf %x 200) .epub/\\000\\000\\000\\000
edit libhwcommon.so $o2 .epub\\000\\000\\000\\000
lib  libBreadCommon.so $(sha "$work/lib/libBreadCommon.so") $(sha "$work/e3")
edit libBreadCommon.so 305 .epub\\000\\000\\000\\000
EOF

export NBE_LIBDIR="$work/lib" NBE_PKGLIB="$work/pkg" NBE_RUN="$work/run" NBE_SW_VERSIONS="$work/sw-versions"

sh "$ctl" check >/dev/null || fail 'check rejected the stock set'
sh "$ctl" prepare || fail 'prepare failed on the stock set'
for n in 1:libContentReader.so 2:libhwcommon.so 3:libBreadCommon.so; do
    [ "$(sha "$work/run/${n#*:}")" = "$(sha "$work/e${n%%:*}")" ] || fail "${n#*:} patched wrong"
done
ls "$work/run" | grep -q '\.new$' && fail 'temporary files left behind'

# a library that is not the stock file: nothing is produced
rm -rf "$work/run"
printf z >> "$work/lib/libBreadCommon.so"
sh "$ctl" prepare 2>/dev/null && fail 'prepare accepted a changed library'
[ -z "$(ls "$work/run" 2>/dev/null)" ] || fail 'partial output left after a refused library'
sh "$ctl" check >/dev/null 2>&1 && fail 'check accepted a changed library'

# unknown firmware
echo 'OTHER 1.0' > "$work/sw-versions"
sh "$ctl" check >/dev/null 2>&1 && fail 'check accepted unknown firmware'

# shipped tables: each lib line has two hashes, each edit names a listed lib
for t in "$here"/data/opt/lib/nls-bookreader-epub/patches/*; do
    awk -v t="$t" '
        /^lib / { if ($3 !~ /^[0-9a-f]{64}$/ || $4 !~ /^[0-9a-f]{64}$/) bad = "hash " $2; libs[$2] = 1; n++ }
        /^edit / { if (!($2 in libs)) bad = "edit before lib " $2; if ($4 !~ /^\.epub\/?(\\000)+$/) bad = "bytes " $4 }
        END { if (n != 3) bad = bad " libs=" n; if (bad != "") { print t ": " bad; exit 1 } }' "$t" || fail "bad table $t"
done

echo 'test-patch: OK'
