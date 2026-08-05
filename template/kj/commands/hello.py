"""Example in-process KJ command."""

from kj.commands import CommandSpec, UsageError


COMMAND = CommandSpec(
    name="hello",
    summary="Print a greeting.",
    usage="kj hello [name]",
    examples=("kj hello", "kj hello Codex"),
)


def run(argv: list[str]) -> int:
    """Print a greeting to the requested name."""

    if len(argv) > 1:
        raise UsageError("hello accepts at most one name")

    name = argv[0] if argv else "world"
    print(f"Hello, {name}!")
    return 0
