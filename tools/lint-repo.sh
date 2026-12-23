#!/usr/bin/env bash
# Repo lint: keeps the prose rulebase healthy. Why each check exists is documented in
# tools/README.md; the short version is that this repo's regression class is dead pointers and
# prose that violates its own style rules, and every check below has caught a real instance.
#
# Checks over every .md file (excluding .git):
#   [link]    relative markdown link targets resolve
#   [ref]     backticked, slash-containing *.md path references resolve (tried against the repo
#             root, skills/<path> for the brain/... convention, and the referencing file's folder;
#             bare filenames without a slash are skipped as unresolvable by convention)
#   [style]   no em-dash character (exemption: writing-style.md, which quotes it to ban it)
#   [privacy] no machine-identifying path shapes (Users/<name>, AppData/Local/Temp)
#
# Check over every file git tracks, and its name:
#   [hidden]  no bidirectional control, zero-width, or tag character, no byte order mark past the
#             start of a file, and no zero byte in a file with a text suffix (any other file
#             holding a zero byte is skipped as binary)
#
# Exit 0 = clean, 1 = findings. POSIX port of lint-repo.ps1; keep both in sync.

set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
fail=0

report() { printf '%s\n' "$1"; fail=1; }

blank_fences() {
    # Reproduces the file with fenced code blocks blanked, preserving line numbers, so the link
    # and ref checks don't parse code samples (a regex like `](Users|home)` reads as a link).
    awk 'BEGIN{fence=0} /^[[:space:]]*```/{fence=!fence; print ""; next} fence{print ""; next} {print}' "$1" 2>/dev/null
}

while IFS= read -r -d '' f; do
    dir="$(dirname "$f")"
    rel="${f#"$root"/}"

    # [link] relative markdown link targets resolve
    while IFS=: read -r ln target; do
        [ -n "$target" ] || continue
        case "$target" in
            http://*|https://*|mailto:*|'#'*) continue ;;
        esac
        t="${target%%#*}"
        [ -n "$t" ] || continue
        [ -e "$dir/$t" ] || report "$rel:$ln: [link] relative link target not found: $target"
    done < <(blank_fences "$f" | grep -noE '\]\([^)]+\)' | sed -E 's/^([0-9]+):\]\((.*)\)$/\1:\2/')

    # [ref] backticked slash-containing .md paths resolve
    while IFS=: read -r ln p; do
        [ -n "$p" ] || continue
        case "$p" in
            */*) ;;
            *) continue ;;
        esac
        if [ ! -e "$root/$p" ] && [ ! -e "$root/skills/$p" ] && [ ! -e "$dir/$p" ]; then
            report "$rel:$ln: [ref] backticked path not found: $p"
        fi
    done < <(blank_fences "$f" | grep -noE '`[A-Za-z0-9._/-]+\.md`' | sed -E 's/^([0-9]+):`(.*)`$/\1:\2/')

    # [style] em-dash ban (writing-style.md quotes the character to ban it)
    if [ "$rel" != "skills/brain/knowledge/writing-style.md" ]; then
        while IFS= read -r hit; do
            report "$rel:${hit%%:*}: [style] em-dash found"
        done < <(grep -n -- '—' "$f" 2>/dev/null)
    fi

    # [privacy] machine-identifying path shapes
    while IFS= read -r hit; do
        report "$rel:${hit%%:*}: [privacy] machine-identifying path shape"
    done < <(grep -nE '[/\\]Users[/\\][A-Za-z0-9._-]+|AppData[/\\]+Local[/\\]+Te?mp' "$f" 2>/dev/null)

done < <(find "$root" -name '*.md' -not -path '*/.git/*' -print0)

# [hidden] bidirectional controls, zero-width characters, a byte order mark past the start of a
# file, and tag characters, matched as UTF-8 bytes in every regular file git tracks and in its name
hidden=$'\xe2\x80[\x8b-\x8f\xaa-\xae]|\xe2\x81[\xa0\xa6-\xa9]|\xef\xbb\xbf|\xf3\xa0[\x80\x81][\x80-\xbf]'
hidden_message='[hidden] bidirectional control, zero-width, or tag character'
# A zero byte, matched as the one byte outside the range 0x01 to 0xff.
zero=$'[^\x01-\xff]'
zero_message='[hidden] zero byte in a text file (re-save it as UTF-8)'
# A name ending in one of these suffixes, in any letter case, is text: a zero byte in it is a
# finding, and the file is still read for hidden characters. Any other file holding a zero byte
# is skipped as binary.
text_suffix='\.(md|sh|ps1|py|json|yml|yaml|toml|tsv|txt|html|css|js|xml|iml|lock|gitignore|gitattributes|editorconfig)$'

is_text_name() {
    local verdict=1
    shopt -s nocasematch
    [[ "$1" =~ $text_suffix ]] && verdict=0
    shopt -u nocasematch
    return "$verdict"
}

tracked="$(mktemp)"
trap 'rm -f "$tracked"' EXIT
if [ ! -e "$root/.git" ] || ! git -C "$root" ls-files -z > "$tracked"; then
    report "lint-repo: [hidden] could not list files (git ls-files failed)"
elif [ -s "$tracked" ]; then
    export LC_ALL=C
    while IFS= read -r -d '' f; do
        if [[ "$f" =~ $hidden ]]; then
            report "$f: $hidden_message in the file name"
        fi
    done < "$tracked"
    # One grep over all tracked files lists the ones holding a zero byte.
    while IFS= read -r -d '' f; do
        file="$root/$f"
        if [ -f "$file" ] && [ ! -L "$file" ] && is_text_name "$f"; then
            report "$f: $zero_message"
        fi
    done < <(cd "$root" && xargs -0 grep -laE --null -e "$zero" -- < "$tracked" 2>/dev/null)
    # One grep over all tracked files picks the few worth reading line by line.
    while IFS= read -r -d '' f; do
        file="$root/$f"
        if [ ! -f "$file" ] || [ -L "$file" ]; then
            continue
        fi
        if ! is_text_name "$f" && ! tr -d '\000' < "$file" | cmp -s - "$file"; then
            continue
        fi
        while IFS= read -r hit; do
            report "$f:${hit%%:*}: $hidden_message"
        done < <(sed $'1s/^\xef\xbb\xbf//' "$file" | grep -naE -e "$hidden")
    done < <(cd "$root" && xargs -0 grep -laE --null -e "$hidden" -- < "$tracked" 2>/dev/null)
fi

if [ "$fail" -eq 0 ]; then
    echo "lint-repo: clean"
else
    echo "lint-repo: findings above"
fi
exit "$fail"
