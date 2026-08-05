# Project KJ Commands

This directory contains this project's developer CLI. Run it from anywhere
inside the project:

```bash
kj help
```

KJ discovers Python modules directly under `kj/commands/`. Files beginning
with `_` are ignored.

Coding agents can discover the same interface with `kj help` and
`kj help <command>`. The project root contains managed KJ guidance in
`AGENTS.md` and a `create-kj-command` skill under `.agents/skills/`.

## Add an in-process command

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

No registry edit is required.

## Wrap an external tool

Use `exec_process()` when the external tool should replace KJ and directly
receive signals and expose its exit status:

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

`exec_process()` accepts optional `cwd` and `env` keyword arguments. Relative
working directories resolve from the project root. Environment values extend
the current environment; a value of `None` removes that variable.

Use `project_root()` from `kj.runtime` when an in-process command needs an
absolute project path.

## Command contract

Every public command module must provide:

- `COMMAND`, exactly a `CommandSpec`.
- A lowercase command name made of letters, digits, and single hyphens.
- Nonblank `summary` and `usage` strings.
- An optional tuple of nonblank examples.
- `run(argv: list[str]) -> int`, returning a status from `0` through `255`.

The name `help` is reserved. Duplicate names prevent the CLI from starting.
The module filename may differ from the command name, though matching them
with hyphens changed to underscores is recommended.

Commands own their argument parsing and may use `argparse`. Raise `UsageError`
for invalid invocation and `CommandError` for expected operational failures.
Unexpected programming errors retain their tracebacks.

The framework handles top-level and command-specific help. A sole `-h` or
`--help` following a command renders its `CommandSpec` without calling
`run()`.

## Check a changed command

Run the focused cases that apply:

```bash
kj help
kj help <command>
kj <command> --help
kj <command> <valid arguments>
kj <command> <invalid arguments>
```

For external wrappers, also check the working directory, environment changes,
exit status, and interruption behavior.

Running KJ executes project-owned Python code. Review command modules before
invoking them.
