"""Public command-authoring API."""

from dataclasses import dataclass

from kj.runtime import CommandError, UsageError


@dataclass(frozen=True)
class CommandSpec:
    """Metadata used to discover and document a command."""

    name: str
    summary: str
    usage: str
    examples: tuple[str, ...] = ()


__all__ = ("CommandError", "CommandSpec", "UsageError")
