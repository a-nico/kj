"""Discover and run project-local KJ commands."""

from __future__ import annotations

import importlib
import pkgutil
import re
import sys
from dataclasses import dataclass
from types import ModuleType
from typing import TextIO

import kj.commands as command_package
from kj.commands import CommandError, CommandSpec, UsageError


_COMMAND_NAME = re.compile(r"[a-z][a-z0-9]*(?:-[a-z0-9]+)*\Z")
_RESERVED_NAMES = {"help"}


class DiscoveryError(RuntimeError):
    """A command module could not be imported or validated."""


@dataclass(frozen=True)
class LoadedCommand:
    spec: CommandSpec
    module: ModuleType


def _module_error(module_name: str, message: str) -> DiscoveryError:
    return DiscoveryError(f"failed to load command module {module_name!r}: {message}")


def _validate_module(module: ModuleType) -> LoadedCommand:
    module_name = module.__name__
    spec = getattr(module, "COMMAND", None)
    run = getattr(module, "run", None)

    if type(spec) is not CommandSpec:
        raise _module_error(module_name, "COMMAND must be a CommandSpec")
    if not callable(run):
        raise _module_error(module_name, "run must be callable")
    if not isinstance(spec.name, str) or not _COMMAND_NAME.fullmatch(spec.name):
        raise _module_error(module_name, f"invalid command name: {spec.name!r}")
    if spec.name in _RESERVED_NAMES:
        raise _module_error(module_name, f"reserved command name: {spec.name!r}")
    if not isinstance(spec.summary, str) or not spec.summary.strip():
        raise _module_error(module_name, "summary must not be blank")
    if not isinstance(spec.usage, str) or not spec.usage.strip():
        raise _module_error(module_name, "usage must not be blank")
    if type(spec.examples) is not tuple or any(
        not isinstance(example, str) or not example.strip()
        for example in spec.examples
    ):
        raise _module_error(module_name, "examples must be a tuple of nonblank strings")

    return LoadedCommand(spec=spec, module=module)


def _discover_commands() -> dict[str, LoadedCommand]:
    module_names = sorted(
        module_info.name
        for module_info in pkgutil.iter_modules(command_package.__path__)
        if not module_info.name.startswith("_")
    )
    commands: dict[str, LoadedCommand] = {}

    for short_name in module_names:
        module_name = f"{command_package.__name__}.{short_name}"
        try:
            module = importlib.import_module(module_name)
        except Exception as error:
            raise _module_error(module_name, str(error)) from None

        loaded = _validate_module(module)
        existing = commands.get(loaded.spec.name)
        if existing is not None:
            raise _module_error(
                module_name,
                f"command {loaded.spec.name!r} is already provided by "
                f"{existing.module.__name__!r}",
            )
        commands[loaded.spec.name] = loaded

    return commands


def _overview(commands: dict[str, LoadedCommand]) -> str:
    lines = ["Usage: kj <command> [arguments...]", "", "Commands:"]
    if commands:
        width = max(len(name) for name in commands)
        for name in sorted(commands):
            lines.append(f"  {name:<{width}}  {commands[name].spec.summary}")
    lines.extend(("", "Run 'kj help <command>' for details."))
    return "\n".join(lines)


def _details(command: LoadedCommand) -> str:
    spec = command.spec
    lines = [f"Usage: {spec.usage}", "", spec.summary]
    if spec.examples:
        lines.extend(("", "Examples:"))
        lines.extend(f"  {example}" for example in spec.examples)
    return "\n".join(lines)


def _print(text: str, *, file: TextIO = sys.stdout) -> None:
    print(text, file=file)


def _dispatch(argv: list[str], commands: dict[str, LoadedCommand]) -> int:
    if not argv or argv in (["-h"], ["--help"]):
        argv = ["help"]

    if argv[0] == "help":
        if len(argv) > 2:
            raise UsageError("help accepts at most one command name")
        if len(argv) == 1:
            _print(_overview(commands))
            return 0
        target = commands.get(argv[1])
        if target is None:
            raise UsageError(f"unknown command {argv[1]!r}")
        _print(_details(target))
        return 0

    command = commands.get(argv[0])
    if command is None:
        _print(f"Error: unknown command {argv[0]!r}", file=sys.stderr)
        _print(_overview(commands), file=sys.stderr)
        return 2

    command_argv = argv[1:]
    if command_argv in (["-h"], ["--help"]):
        _print(_details(command))
        return 0

    status = command.module.run(command_argv)
    if type(status) is not int or not 0 <= status <= 255:
        raise TypeError(
            f"{command.module.__name__}.run() returned invalid status {status!r}"
        )
    return status


def main(argv: list[str]) -> int:
    """Run KJ with an explicit argument list."""

    try:
        try:
            commands = _discover_commands()
        except DiscoveryError as error:
            print(f"kj: {error}", file=sys.stderr)
            return 1

        return _dispatch(argv, commands)
    except UsageError as error:
        print(f"Error: {error}", file=sys.stderr)
        return 2
    except CommandError as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("Aborted.", file=sys.stderr)
        return 130


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
