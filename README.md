# KJ CLI

KJ CLI keeps project-specific developer commands inside the project. Add a
module under `kj/commands/`, then run it with `kj <command>` from anywhere in
that project.

## Install

KJ requires Python 3.10+.

Install into a target project:

```bash
./install.sh --target /path/to/project
```

Or install into the current directory:

```bash
cd /path/to/project
/path/to/kj-cli/install.sh
```

This installs a shared launcher at `~/.local/bin/kj` and creates the project
files KJ needs under `kj/`.

If `~/.local/bin` is not on `PATH`:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

## Use

```bash
kj
kj help
kj help <command>
```

The launcher finds the nearest project and runs its local KJ command.

Python resolution order:

1. `KJ_PYTHON`
2. `.venv/bin/python`
3. `python3`

## Add a command

Create `kj/commands/greet.py`:

```python
from kj.commands import CommandSpec, UsageError

COMMAND = CommandSpec(
    name="greet",
    summary="Greet someone.",
    usage="kj greet <name>",
    examples=("kj greet Ada",),
)


def run(argv: list[str]) -> int:
    if len(argv) != 1:
        raise UsageError("greet requires one name")
    print(f"Hello, {argv[0]}!")
    return 0
```

Then run:

```bash
kj help greet
kj greet Ada
```

## Notes

- Agents should start with `kj help` and `kj help <command>`.
- Command-authoring guidance lives in `.agents/skills/create-kj-command/SKILL.md`.
- See `docs/kj-cli-design.md` for full design details.
- Only run KJ in projects you trust.
