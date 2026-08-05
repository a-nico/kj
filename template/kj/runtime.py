"""Shared runtime helpers for KJ commands."""

from __future__ import annotations

import os
from collections.abc import Mapping, Sequence
from pathlib import Path
from typing import NoReturn


class CommandError(RuntimeError):
    """Expected operator-facing command failure."""


class UsageError(CommandError):
    """Invalid command invocation."""


def project_root() -> Path:
    """Return the directory containing the installed ``kj`` package."""

    return Path(__file__).resolve().parent.parent


def exec_process(
    argv: Sequence[str],
    *,
    cwd: Path | str | None = None,
    env: Mapping[str, str | None] | None = None,
) -> NoReturn:
    """Replace KJ with an external process."""

    final_argv = tuple(argv)
    if not final_argv:
        raise ValueError("exec_process argv must not be empty")
    if any(not isinstance(argument, str) for argument in final_argv):
        raise TypeError("exec_process arguments must be strings")

    root = project_root()
    final_cwd = root if cwd is None else Path(cwd)
    if not final_cwd.is_absolute():
        final_cwd = root / final_cwd
    final_cwd = final_cwd.resolve()
    if not final_cwd.is_dir():
        raise CommandError(f"working directory does not exist: {final_cwd}")

    final_env = os.environ.copy()
    if env is not None:
        for key, value in env.items():
            if not isinstance(key, str):
                raise TypeError("environment keys must be strings")
            if value is None:
                final_env.pop(key, None)
            elif isinstance(value, str):
                final_env[key] = value
            else:
                raise TypeError("environment values must be strings or None")

    original_cwd = Path.cwd()
    os.chdir(final_cwd)
    try:
        os.execvpe(final_argv[0], final_argv, final_env)
    except OSError as error:
        os.chdir(original_cwd)
        raise CommandError(
            f"could not execute {final_argv[0]!r}: {error.strerror or error}"
        ) from None
    except BaseException:
        os.chdir(original_cwd)
        raise

    raise AssertionError("os.execvpe returned unexpectedly")
