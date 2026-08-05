---
name: create-kj-command
description: Add or modify project-local KJ CLI commands. Use when asked to create, implement, extend, or change a command under kj/commands, including Python commands and wrappers around external project tools.
---

# Create KJ Command

## Inspect the project

1. Run `kj help` to discover the current public commands.
2. When modifying a command, run `kj help <command>` and inspect its module.
3. Read `kj/README.md`, nearby modules under `kj/commands/`, and applicable
   project instructions.
4. Confirm the requested interface, expected failures, and whether the command
   should run Python logic or replace itself with an external process.

## Implement the command

- Add or edit one public module directly under `kj/commands/`. Do not edit a
  registry; KJ discovers modules automatically.
- Define exactly one `COMMAND = CommandSpec(...)` and a callable
  `run(argv: list[str]) -> int`.
- Use a lowercase command name containing letters, digits, and single hyphens.
  Name the module similarly, replacing hyphens with underscores. Do not use the
  reserved name `help`.
- Write concise `summary`, `usage`, and representative `examples` values.
- Parse only the arguments after the command name. Return an integer status
  from `0` through `255`.
- Raise `UsageError` for invalid invocation and `CommandError` for expected
  operational failures. Let unexpected programming errors retain tracebacks.
- Keep heavy or optional imports inside `run()`.

For in-process commands, use the public authoring API:

```python
from kj.commands import CommandError, CommandSpec, UsageError
from kj.runtime import project_root
```

Use `project_root()` when an absolute project path is needed.

For a thin wrapper that should preserve the external tool's signals and exit
status, call:

```python
from kj.runtime import exec_process

exec_process(("tool", *argv), cwd=None, env=None)
```

Relative `cwd` values resolve from the project root. Environment string values
override the current environment and `None` removes a variable.

## Verify focused behavior

Run only the cases relevant to the changed command:

```text
kj help
kj help <command>
kj <command> --help
kj <command> <valid arguments>
kj <command> <invalid arguments>
```

For external wrappers, also verify argument forwarding, working directory,
environment changes, native exit status, and interruption behavior. Confirm
that overview and detailed help describe the implemented behavior before
finishing.
