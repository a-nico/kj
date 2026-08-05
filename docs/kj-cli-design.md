# KJ CLI — Prototype Design

Status: implementation specification  
Runtime: Python 3.10+ and a POSIX shell  
Distribution: local source checkout only

## 1. Purpose

`kj-cli` is a small framework for adding a project-owned developer CLI to an
existing directory. Commands live in the project's `kj/commands/` directory,
are discovered automatically, and are invoked as `kj <command>` from anywhere
inside the project.

The prototype must prove that project-local commands can be easy to add,
consistent to invoke, and capable of either running Python logic or handing
control to an external process. It does not attempt to solve remote
distribution, upgrades, or system-wide command discovery.

### Goals

- Install a working CLI into an existing directory from a local checkout.
- Add a command by creating one Python module without editing a registry.
- Provide deterministic overview and command-specific help.
- Give command authors a small, documented API.
- Resolve the project root independently of the invocation directory.
- Hand off to external tools with their exit status and signals intact.
- Fail predictably for invalid usage and expected command errors.
- Require no third-party Python packages.

### Deferred

- Remote or `curl` installation and tagged release archives.
- Upgrades, overwrite flags, and framework compatibility guarantees.
- `kj new`, command aliases, nested framework subcommands, and completion.
- `BaseCommand`, `ExecCommand`, and `ExecSpec` abstractions.
- Installer race hardening, archive inspection, and symlink-chain resolution.
- Contribution guides and release tools.
- CI and a Linux/macOS/WSL compatibility matrix.

## 2. User Experience

Install from a checkout:

```bash
./install.sh --target /path/to/project
```

When `--target` is omitted, installation targets the current directory.

Run the installed CLI from the project root:

```bash
kj
kj help
kj help hello
kj hello
kj hello Codex
```

The shared `~/.local/bin/kj` dispatcher walks upward from the current directory
and runs the nearest executable `kj/bin/kj`. The project-local executable
remains available as a fallback.

Running KJ executes Python code owned by the project. Users must trust and
review the project directory before invoking its commands.

## 3. Layout

The source repository has this shape:

```text
kj-cli/
├── template/
│   ├── .agents/
│   │   └── skills/
│   │       └── create-kj-command/
│   │           ├── agents/
│   │           │   └── openai.yaml
│   │           └── SKILL.md
│   ├── AGENTS.md
│   └── kj/
│       └── ...
├── docs/
│   └── kj-cli-design.md
├── install.sh
├── launcher/
│   └── kj
├── README.md
└── LICENSE
```

After installation, the target contains the `kj/` subtree, a managed KJ section
in its root `AGENTS.md`, and
`.agents/skills/create-kj-command/`. The user's `~/.local/bin/kj` contains the
shared dispatcher. The framework owns the initially copied files and managed
section. Project-specific command modules and all `AGENTS.md` content outside
the KJ markers belong to the consuming project.

Do not add packaging metadata or runtime dependencies. The installed directory
is an importable Python package because the launcher changes to the project
root before running `python -m kj`.

## 4. Installer

### Interface

```text
install.sh [--target PATH] [--help]
```

- `--target PATH` selects an existing target directory.
- With no `--target`, use the original physical current directory.
- `--help` prints usage and exits without mutation.
- Unknown options, a repeated `--target`, or a missing value print usage to
  stderr and exit `2`.

The installer is a Bash script using `set -eu`. It is local-only: locate
`template/kj` and `launcher/kj` relative to the installer script and never
access the network. Installer-script symlinks are outside the prototype
contract.

### Python selection

The installer and project launcher use the same selection order:

1. If `KJ_PYTHON` is nonempty, treat it as an authoritative executable path or
   command name. Fail without fallback when it is missing, non-executable, or
   older than Python 3.10.
2. Otherwise try `<target>/.venv/bin/python`, then `python3` from `PATH`.
3. Skip missing or incompatible automatic candidates and select the first one
   running Python 3.10 or newer.
4. Fail with a concise message listing the attempted candidates when none work.

`KJ_PYTHON` names one executable and does not contain interpreter arguments.
Check versions without third-party modules.

### Installation behavior

Before copying:

- Resolve a relative target against the original current directory.
- Convert the target to an absolute physical path.
- Require it to be an existing, writable directory.
- Require the adjacent template and `template/kj/bin/kj` to exist.
- Require the adjacent `template/AGENTS.md` and `create-kj-command` skill.
- Require the adjacent shared launcher to exist.
- Select a compatible Python interpreter.
- Refuse `<target>/kj` if it already exists in any form.
- Refuse symlinked or non-directory `.agents` path components and any existing
  `.agents/skills/create-kj-command` path.
- Require an existing `AGENTS.md` to be a readable, writable, nonsymlink
  regular file. Refuse duplicate, unmatched, or reversed KJ section markers.
- Require an absolute, nonempty `HOME`.
- If `~/.local/bin/kj` exists, require it to be a regular, nonsymlink file
  identical to `launcher/kj`; otherwise refuse to overwrite it.

Stage `template/kj`, the agent skill, and the merged `AGENTS.md` under a
`mktemp` directory created beneath the target. When `AGENTS.md` already
contains one valid managed KJ section, replace only that section; otherwise
append it with a blank-line separator. Preserve all existing bytes outside the
markers. Publish the staged project files and shared launcher, rolling back
files created or replaced by the failed attempt. Atomic multi-file publication
and concurrent installers are outside the prototype contract.

On success, disable the cleanup trap and print:

- The installed `kj/` path.
- The root agent instructions and project skill paths.
- The selected Python executable.
- The shared launcher path.
- A `PATH` warning with `export PATH="$HOME/.local/bin:$PATH"` when needed.
- `cd <target> && kj help`.

The installer modifies only `<target>/kj`, the managed section in
`<target>/AGENTS.md`, `<target>/.agents/skills/create-kj-command`, and
`~/.local/bin/kj`.

## 5. Launchers

### Shared dispatcher

`launcher/kj` uses `#!/bin/sh` and `set -eu`. The installer copies it to
`~/.local/bin/kj`.

Starting from `pwd -P`, walk upward one directory at a time. At each level,
execute the first executable `kj/bin/kj` found and pass through all arguments.
Stop at `/`. This makes the nearest initialized project win in nested layouts.

When no project is found, print the starting directory and a concise
explanation to stderr, then exit `1`. Do not inspect Git metadata.

### Project-local launcher

`template/kj/bin/kj` uses `#!/bin/sh` and `set -eu`.

It must:

1. Resolve the directory containing the launcher without relying on the
   caller's current working directory.
2. Treat two parents above `kj/bin/kj` as the project root.
3. Select Python using the rules in section 4.
4. Change to the project root.
5. Replace itself with:

   ```bash
   exec "$python_bin" -m kj "$@"
   ```

Failures use the `kj:` prefix, write to stderr, and exit `1`. Paths containing
spaces must work. Resolving a symlinked launcher is explicitly unsupported.

## 6. Command API

`kj.commands` exposes the complete command-authoring API:

```python
from dataclasses import dataclass

from kj.runtime import CommandError, UsageError


@dataclass(frozen=True)
class CommandSpec:
    name: str
    summary: str
    usage: str
    examples: tuple[str, ...] = ()
```

It re-exports `CommandError` and `UsageError`, allowing command modules to use:

```python
from kj.commands import CommandError, CommandSpec, UsageError
```

Each public module directly under `kj.commands` defines exactly one command
through two module attributes:

```python
COMMAND = CommandSpec(
    name="hello",
    summary="Print a greeting.",
    usage="kj hello [name]",
    examples=("kj hello", "kj hello Codex"),
)


def run(argv: list[str]) -> int:
    name = argv[0] if argv else "world"
    if len(argv) > 1:
        raise UsageError("hello accepts at most one name")
    print(f"Hello, {name}!")
    return 0
```

The framework passes only arguments following the command name. Commands may
use `argparse`; its normal `SystemExit` and status `2` behavior may propagate.
Heavy or optional project imports should remain inside `run()`.

### Discovery and validation

At startup, enumerate direct modules under `kj.commands` with
`pkgutil.iter_modules`. Ignore modules whose names begin with `_`, sort the
remaining module names, and import them in that order.

For every discovered module:

- Require `COMMAND` to be exactly a `CommandSpec`.
- Require `run` to be callable.
- Require `name` to match `[a-z][a-z0-9]*(?:-[a-z0-9]+)*`.
- Reserve the name `help` for the framework.
- Require nonblank `summary` and `usage` strings.
- Require `examples` to be a tuple containing only nonblank strings.
- Reject duplicate command names and identify both modules in the error.

After `run()` returns, require `type(status) is int` and `0 <= status <= 255`.
An invalid return is a programmer error and retains a traceback.

There is no relationship between a module's filename and its public command
name, although matching names with hyphens converted to underscores is the
documented convention.

## 7. Help and Dispatch

The supported forms are:

```text
kj
kj help
kj -h
kj --help
kj help <command>
kj <command> -h
kj <command> --help
kj <command> [arguments...]
```

An empty argument list and exact `-h` or `--help` normalize to `help`.

Overview help is deterministic and written to stdout:

```text
Usage: kj <command> [arguments...]

Commands:
  hello  Print a greeting.

Run 'kj help <command>' for details.
```

Command names are alphabetical. Pad the names only enough to align summaries;
do not use color or terminal-width-dependent formatting.

`kj help <command>` and a sole `-h` or `--help` after a command render:

```text
Usage: kj hello [name]

Print a greeting.

Examples:
  kj hello
  kj hello Codex
```

Omit the examples section when no examples exist. Detailed help is rendered
from `CommandSpec` without calling `run()`. More than one argument to `help`
raises `UsageError`. An unknown help target is also a usage error.

For normal dispatch, resolve the first argument as a command name, then pass
the remaining arguments unchanged to its `run()` function. Only an exact
single `-h` or `--help` argument is intercepted.

### Exit and error behavior

- Successful help exits `0`.
- Unknown top-level commands print `Error: unknown command '<name>'`, followed
  by overview help on stderr, and exit `2`.
- `UsageError` prints `Error: <message>` on stderr and exits `2`.
- `CommandError` prints `Error: <message>` on stderr and exits `1`.
- `KeyboardInterrupt` prints `Aborted.` on stderr and exits `130`.
- Discovery or import failures print the module name and error on stderr and
  exit `1`.
- Unexpected exceptions raised while a command runs retain their traceback.

`kj.__main__` exposes:

```python
def main(argv: list[str]) -> int: ...
```

The module guard is:

```python
raise SystemExit(main(sys.argv[1:]))
```

## 8. Runtime Helpers

`kj.runtime` exposes:

```python
class CommandError(RuntimeError):
    """Expected operator-facing command failure."""


class UsageError(CommandError):
    """Invalid command invocation."""


def project_root() -> Path: ...


def exec_process(
    argv: Sequence[str],
    *,
    cwd: Path | str | None = None,
    env: Mapping[str, str | None] | None = None,
) -> NoReturn: ...
```

### `project_root()`

Resolve the installed `kj` package directory and return its parent. This is the
project installation root and does not depend on the current directory or Git
metadata.

### `exec_process()`

- Require at least one argument and require every argument to be a string.
- Default `cwd` to `project_root()`.
- Resolve a relative `cwd` against `project_root()`.
- Require the resolved working directory to exist and be a directory.
- Copy the current environment, apply string values from `env`, and remove
  variables whose value is `None`.
- Treat invalid Python argument or environment types as programmer errors.
- Change to the validated working directory and call `os.execvpe`.
- If execution fails, restore the original working directory and raise
  `CommandError` naming the executable and operating-system error.

Successful execution never returns. Process replacement ensures that signals
and exit behavior belong directly to the external tool.

A thin external command therefore looks like:

```python
from kj.commands import CommandSpec
from kj.runtime import exec_process

COMMAND = CommandSpec(
    name="tests",
    summary="Run the project tests.",
    usage="kj tests [pytest arguments...]",
    examples=("kj tests", "kj tests -q"),
)


def run(argv: list[str]) -> int:
    exec_process(("python3", "-m", "pytest", *argv))
```

## 9. Agent Integration

The installer adds one concise, always-on section to the project root
`AGENTS.md`, delimited by `<!-- kj-cli:begin -->` and
`<!-- kj-cli:end -->`. It tells agents to discover commands through `kj help`,
inspect details with `kj help <command>`, prefer a matching KJ command, and
avoid inventing commands. Existing instructions outside those markers remain
unchanged.

The portable `create-kj-command` skill lives at
`.agents/skills/create-kj-command/SKILL.md`. Its metadata triggers when an
agent is asked to add or modify a project command. Its body directs the agent
to inspect current help and project conventions, choose in-process logic or
`exec_process`, use the public command API, and run focused checks. The skill
has no scripts, assets, dependencies, or duplicated command reference; it
points agents to the installed `kj/README.md` for the full contract.

The skill also includes `agents/openai.yaml` for Codex UI metadata. Other
agents may ignore that optional file without affecting the portable
`SKILL.md`.

## 10. Documentation

The root `README.md` contains:

1. A one-sentence description.
2. Local installation and a one-minute quick start.
3. The source and installed layouts.
4. The prototype limitations.
5. The warning that KJ runs project-owned code.

The installed `kj/README.md` contains:

- The complete `CommandSpec` and module contract.
- The discovery and naming rules.
- The `hello` in-process example.
- A complete external-command example using `exec_process`.
- `project_root()`, argument parsing, errors, help, and exit-status behavior.
- Targeted checks to run after adding or changing a command.

Documentation must not suggest remote installation, upgrades, or features
listed as deferred.

The root and installed READMEs also explain the managed instructions, skill
location, and agent help workflow.

## 11. Manual Verification

Before considering the prototype complete, use disposable directories to
verify:

1. `--help`, default-target installation, and explicit-target installation.
2. Installation into a path containing spaces and a directory without Git.
3. Refusal when `kj/` already exists, without changing it.
4. Selection of `KJ_PYTHON`, `.venv/bin/python`, and `python3`, including
   invalid or incompatible candidates.
5. `kj`, `kj help`, both top-level help flags, detailed help, and command help
   flags.
6. The example command with zero, one, and invalid extra arguments.
7. Unknown-command, `UsageError`, `CommandError`, and invalid-return behavior.
8. Discovery of a new command module without registry edits.
9. A command whose filename differs from its public command name.
10. Rejection of malformed specifications, reserved names, and duplicate names.
11. External argument, working-directory, environment, exit-status, and signal
    forwarding.
12. Shared-dispatcher invocation from the project root and nested directories.
13. Selection of the nearest project in a nested project layout.
14. A concise failure when `kj` is run outside an initialized project.
15. Creation of `AGENTS.md` and the project skill in a fresh target.
16. Preservation of existing `AGENTS.md` bytes outside an appended or replaced
    managed KJ section.
17. Refusal of malformed markers, unsafe agent-path symlinks, and an existing
    skill path without leaving installed target files behind.
18. Skill-guided creation of one in-process command and one external wrapper,
    including their focused help, argument, error, and process checks.

No automated test suite or CI is required for the prototype.

## 12. Acceptance Criteria

The prototype is complete when:

- A local checkout installs `kj/` into an existing project without overwriting
  an existing path.
- Installation safely merges the managed KJ section into `AGENTS.md` and
  installs the portable `create-kj-command` skill.
- Agent-path collisions and malformed managed sections fail before existing
  project content is changed.
- The installer creates or accepts an identical shared launcher without
  overwriting a different one.
- `kj help` works from the project root and nested directories.
- The shared dispatcher selects the nearest initialized project.
- The installed launcher reliably selects Python 3.10+ and starts the CLI.
- Help output is deterministic and derived from discovered command metadata.
- Adding one valid module makes a command available without framework edits.
- Invalid command modules fail with an actionable module-specific error.
- Commands receive their arguments unchanged and return a defined exit status.
- Expected usage and operator failures do not show tracebacks.
- Unexpected programmer errors do show tracebacks.
- `project_root()` works independently of the invocation directory and Git.
- External commands receive the requested cwd and environment while preserving
  native signals and exit behavior.
- The installed README is sufficient to add and manually verify a command
  without consulting the source repository.
- Coding agents can discover current commands from text help and load focused
  authoring guidance only when adding or modifying a command.
