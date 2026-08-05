#!/usr/bin/env bash
set -eu

usage() {
    cat <<'EOF'
Usage: install.sh [--target PATH] [--help]

Install the KJ CLI prototype into an existing project directory.
EOF
}

fail() {
    printf 'install.sh: %s\n' "$1" >&2
    exit "${2:-1}"
}

original_pwd=$(pwd -P)
target_arg=
target_seen=0

while [ "$#" -gt 0 ]; do
    case "$1" in
        --help)
            usage
            exit 0
            ;;
        --target)
            [ "$target_seen" -eq 0 ] || {
                usage >&2
                fail "--target may only be provided once" 2
            }
            [ "$#" -ge 2 ] || {
                usage >&2
                fail "--target requires a path" 2
            }
            target_arg=$2
            target_seen=1
            shift 2
            ;;
        *)
            usage >&2
            fail "unknown option: $1" 2
            ;;
    esac
done

if [ "$target_seen" -eq 0 ]; then
    target=$original_pwd
elif [[ "$target_arg" = /* ]]; then
    target=$target_arg
else
    target=$original_pwd/$target_arg
fi

[ -d "$target" ] || fail "target is not an existing directory: $target"
target=$(cd -- "$target" && pwd -P)
[ -w "$target" ] || fail "target is not writable: $target"

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
template_dir=$script_dir/template/kj
agents_template=$script_dir/template/AGENTS.md
skill_source=$script_dir/template/.agents/skills/create-kj-command
launcher_source=$script_dir/launcher/kj
[ -d "$template_dir" ] || fail "template not found: $template_dir"
[ -f "$template_dir/bin/kj" ] || fail "template launcher not found: $template_dir/bin/kj"
[ -f "$agents_template" ] || fail "agent instructions not found: $agents_template"
[ -f "$skill_source/SKILL.md" ] || fail "agent skill not found: $skill_source"
[ -f "$launcher_source" ] || fail "shared launcher not found: $launcher_source"

[ -n "${HOME:-}" ] || fail "HOME must be set to install the shared launcher"
[[ "$HOME" = /* ]] || fail "HOME must be an absolute path: $HOME"
launcher_dir=$HOME/.local/bin
launcher_dest=$launcher_dir/kj

launcher_exists=0
if [ -e "$launcher_dest" ] || [ -L "$launcher_dest" ]; then
    if [ -f "$launcher_dest" ] &&
        [ ! -L "$launcher_dest" ] &&
        cmp -s "$launcher_source" "$launcher_dest"; then
        launcher_exists=1
    else
        fail "refusing to overwrite different launcher: $launcher_dest"
    fi
fi

if [ -e "$target/kj" ] || [ -L "$target/kj" ]; then
    fail "refusing to overwrite existing path: $target/kj"
fi

agents_dir=$target/.agents
skills_dir=$agents_dir/skills
skill_dest=$skills_dir/create-kj-command
agents_dest=$target/AGENTS.md

for directory in "$agents_dir" "$skills_dir"; do
    if [ -e "$directory" ] || [ -L "$directory" ]; then
        if [ ! -d "$directory" ] || [ -L "$directory" ]; then
            fail "refusing unsafe agent directory: $directory"
        fi
    fi
done

if [ -e "$skill_dest" ] || [ -L "$skill_dest" ]; then
    fail "refusing to overwrite existing agent skill: $skill_dest"
fi

agents_existed=0
if [ -e "$agents_dest" ] || [ -L "$agents_dest" ]; then
    if [ ! -f "$agents_dest" ] || [ -L "$agents_dest" ]; then
        fail "refusing unsafe agent instructions path: $agents_dest"
    fi
    [ -r "$agents_dest" ] && [ -w "$agents_dest" ] ||
        fail "agent instructions are not readable and writable: $agents_dest"
    agents_existed=1
fi

resolve_python() {
    local candidate=$1
    local resolved

    if [[ "$candidate" == */* ]]; then
        if [[ "$candidate" = /* ]]; then
            resolved=$candidate
        else
            resolved=$target/$candidate
        fi
        [ -x "$resolved" ] || return 1
        printf '%s\n' "$resolved"
        return 0
    fi

    resolved=$(command -v -- "$candidate" 2>/dev/null) || return 1
    [ -x "$resolved" ] || return 1
    printf '%s\n' "$resolved"
}

python_supported() {
    "$1" -c 'import sys; raise SystemExit(sys.version_info < (3, 10))' \
        >/dev/null 2>&1
}

python_bin=
attempted=

if [ -n "${KJ_PYTHON:-}" ]; then
    attempted=$KJ_PYTHON
    python_bin=$(resolve_python "$KJ_PYTHON") ||
        fail "KJ_PYTHON is missing or not executable: $KJ_PYTHON"
    python_supported "$python_bin" ||
        fail "KJ_PYTHON must be Python 3.10 or newer: $python_bin"
else
    for candidate in "$target/.venv/bin/python" python3; do
        if [ -n "$attempted" ]; then
            attempted="$attempted, $candidate"
        else
            attempted=$candidate
        fi
        resolved=$(resolve_python "$candidate" || true)
        if [ -n "$resolved" ] && python_supported "$resolved"; then
            python_bin=$resolved
            break
        fi
    done
    [ -n "$python_bin" ] ||
        fail "Python 3.10 or newer not found; attempted: $attempted"
fi

stage_dir=$(mktemp -d "$target/.kj-install.XXXXXX")
stage_kj=$stage_dir/kj
stage_skill=$stage_dir/create-kj-command
stage_agents=$stage_dir/AGENTS.md
agents_backup=$stage_dir/AGENTS.original

kj_published=0
skill_published=0
agents_published=0
agents_dir_created=0
skills_dir_created=0
launcher_created=0
install_succeeded=0

cleanup() {
    status=$?
    trap - EXIT HUP INT TERM
    set +e

    if [ "$install_succeeded" -eq 0 ]; then
        if [ "$agents_published" -eq 1 ]; then
            if [ "$agents_existed" -eq 1 ]; then
                mv -f -- "$agents_backup" "$agents_dest"
            else
                rm -f -- "$agents_dest"
            fi
        fi
        if [ "$kj_published" -eq 1 ]; then
            rm -rf -- "$target/kj"
        fi
        if [ "$skill_published" -eq 1 ]; then
            rm -rf -- "$skill_dest"
        fi
        if [ "$skills_dir_created" -eq 1 ]; then
            rmdir -- "$skills_dir" 2>/dev/null
        fi
        if [ "$agents_dir_created" -eq 1 ]; then
            rmdir -- "$agents_dir" 2>/dev/null
        fi
        if [ "$launcher_created" -eq 1 ]; then
            rm -f -- "$launcher_dest"
        fi
    fi

    if [ -n "${stage_dir:-}" ] && [ -d "$stage_dir" ]; then
        rm -rf -- "$stage_dir"
    fi
    exit "$status"
}
trap cleanup EXIT HUP INT TERM

cp -R "$template_dir" "$stage_kj"
cp -R "$skill_source" "$stage_skill"
chmod +x "$stage_kj/bin/kj"

if [ "$agents_existed" -eq 1 ]; then
    cp -p "$agents_dest" "$stage_agents"
    cp -p "$agents_dest" "$agents_backup"
fi

"$python_bin" - "$agents_dest" "$agents_template" "$stage_agents" <<'PY'
from pathlib import Path
import sys

destination = Path(sys.argv[1])
template_path = Path(sys.argv[2])
output_path = Path(sys.argv[3])
begin = b"<!-- kj-cli:begin -->"
end = b"<!-- kj-cli:end -->"


def fail(message: str) -> None:
    print(f"install.sh: {message}", file=sys.stderr)
    raise SystemExit(1)


template = template_path.read_bytes()
if template.count(begin) != 1 or template.count(end) != 1:
    fail(f"invalid managed agent instructions template: {template_path}")
template_start = template.index(begin)
template_end = template.index(end)
if template_start > template_end:
    fail(f"invalid managed agent instructions template: {template_path}")

existing = destination.read_bytes() if destination.exists() else b""
begin_count = existing.count(begin)
end_count = existing.count(end)
if begin_count != end_count or begin_count > 1:
    fail(f"malformed managed KJ section in {destination}")
if begin_count == 1 and existing.index(begin) > existing.index(end):
    fail(f"malformed managed KJ section in {destination}")

replacement = template.rstrip(b"\r\n")
if begin_count == 1:
    start = existing.index(begin)
    finish = existing.index(end, start) + len(end)
    merged = existing[:start] + replacement + existing[finish:]
elif not existing:
    merged = template
else:
    newline = b"\r\n" if b"\r\n" in existing else b"\n"
    separator = newline if existing.endswith((b"\n", b"\r\n")) else newline * 2
    merged = existing + separator + template

output_path.write_bytes(merged)
PY

if [ -e "$target/kj" ] || [ -L "$target/kj" ]; then
    fail "refusing to overwrite path created during installation: $target/kj"
fi
if [ -e "$skill_dest" ] || [ -L "$skill_dest" ]; then
    fail "refusing to overwrite agent skill created during installation: $skill_dest"
fi

if [ ! -d "$agents_dir" ]; then
    mkdir "$agents_dir"
    agents_dir_created=1
fi
if [ ! -d "$skills_dir" ]; then
    mkdir "$skills_dir"
    skills_dir_created=1
fi

mv "$stage_skill" "$skill_dest"
skill_published=1
mv "$stage_kj" "$target/kj"
kj_published=1
mv -f -- "$stage_agents" "$agents_dest"
agents_published=1

mkdir -p "$launcher_dir"
if [ "$launcher_exists" -eq 0 ]; then
    cp "$launcher_source" "$launcher_dest"
    launcher_created=1
fi
chmod +x "$launcher_dest"

install_succeeded=1
rm -rf -- "$stage_dir"
stage_dir=
trap - EXIT HUP INT TERM

printf 'Installed KJ CLI at %s\n' "$target/kj"
printf 'Agent instructions: %s\n' "$agents_dest"
printf 'Agent skill: %s\n' "$skill_dest"
printf 'Python: %s\n' "$python_bin"
printf 'Launcher: %s\n' "$launcher_dest"
case ":${PATH:-}:" in
    *":$launcher_dir:"*) ;;
    *)
        printf 'Add the launcher to PATH:\n'
        printf '  export PATH="%s:$PATH"\n' "$launcher_dir"
        ;;
esac
printf 'Next: cd "%s" && kj help\n' "$target"
