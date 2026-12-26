#!/usr/bin/env python3
"""Checks that the commands, lines and flows shown in the guides can be read by the otto they
describe, without running any of them.

It takes from every guide in docs/ (the generated reference aside), the README, CONTRIBUTING.md,
AGENTS.md and the skill:

- each `otto` command in a ```bash block or in the text, which the hidden command `otto parse`
  reads, with the lines a `do` is given;
- each line in the text (`press "Save"`) and in a ```lines block;
- each flow, or list of steps, in a ```yaml block, and each step in the text (`- press "Save"`),
  which `otto flow check` reads.

A placeholder such as <pid> or <el> stands for something, what is in square brackets is tried both
ways, and a command the text only names, such as `otto see`, has to be one there is. Old commands belong in the first column of a table under a heading `2.x`, which is left
out.

Usage:
    python3 scripts/check_examples.py [--cli PATH] [--list]

--cli names the otto binary (default: the debug build). --list prints every example it found.
"""

import argparse
import concurrent.futures
import itertools
import re
import shlex
import subprocess
import sys
import tempfile
from pathlib import Path

from gen_reference import helped

ROOT = Path(__file__).resolve().parent.parent
COMMANDS = ("otto", "otto-dev")
FENCE = re.compile(r"^( *)```(\w*)\n(.*?)^\1```$", re.MULTILINE | re.DOTALL)
CODE = re.compile(r"(?<!`)`([^`]+)`(?!`)")
PLACEHOLDER = re.compile(r"<([a-z][^<>\n]*)>")
STANDS_FOR = {
    "el": '"Save"', "n": "2", "seconds": "2", "dir": "down", "x": "10", "y": "20", "w": "900", "h": "600",
    "url": "https://example.com", "file or url": "https://example.com", "file or address": "https://example.com",
    "path": "/tmp/example", "file": "/tmp/example.mov", "state": "on", 'state or "text"': "on", "keys": "cmd+s",
    "agent": "claude", "command": "press", "verb": "press", "latitude": "37.33", "longitude": "-122.03",
}


def files():
    guides = sorted((ROOT / "docs").glob("*.md"))
    return [ROOT / "README.md", ROOT / "CONTRIBUTING.md", ROOT / "AGENTS.md", *guides, ROOT / "skills" / "otto" / "SKILL.md"]


def filled(text):
    """`text` with something in the place of each placeholder."""
    return PLACEHOLDER.sub(lambda match: STANDS_FOR.get(match[1], "example"), text)


def forms(text):
    """What `text` stands for: every way to take what it has in square brackets."""
    parts = re.split(r"\[([^\[\]]*)\]", text)
    choices = [[part] if index % 2 == 0 else ["", *part.split("|")] for index, part in enumerate(parts)]
    return [" ".join("".join(way).split()) for way in itertools.product(*choices)]


def without_old_columns(text):
    """`text` without the first column of each table whose heading is `2.x`."""
    kept, old = [], False
    for line in text.split("\n"):
        if not line.startswith("|"):
            old = False
        elif re.match(r"\| *2\.x", line):
            old = True
        kept.append(re.sub(r"^\|(?:\\\||[^|])*\|", "|", line) if old else line)
    return "\n".join(kept)


def shell_commands(block):
    """The words of each otto command in a shell block."""
    for line in re.sub(r"\\\n", " ", block).split("\n"):
        lexer = shlex.shlex(filled(line), posix=True, punctuation_chars=True)
        lexer.whitespace_split = True
        lexer.commenters = "#"
        words = []
        for word in [*lexer, ";"]:
            if word and set(word) <= set(";&|()<>"):
                while words and re.fullmatch(r"\w+=.*", words[0]):
                    words.pop(0)
                if words and words[0] in COMMANDS:
                    yield words[1:]
                words = []
            else:
                words.append(word)


def named(words):
    """Whether the text only names a command, as in `otto see`, and gives nothing with it."""
    return all(re.fullmatch(r"[a-z][a-z-]*", word) for word in words)


def is_flow(block):
    """Whether a yaml block is a flow, or a list of steps of one."""
    return re.search(r"^(setup|steps|teardown):", block, re.MULTILINE) or block.lstrip().startswith("- ")


def flow(block):
    """A whole flow of `block`, which is one already or a list of steps."""
    if not block.lstrip().startswith("- "):
        return block
    return "name: Example\napp: Example\nsteps:\n" + re.sub(r"^", "  ", block, flags=re.MULTILINE) + "\n"


def examples(text, verbs):
    """The examples in `text`: `command` or `name` with its words, `line` or `flow` with its text."""
    text = without_old_columns(text)
    for match in FENCE.finditer(text):
        language, block = match[2], re.sub("^" + match[1], "", match[3], flags=re.MULTILINE)
        if language == "bash":
            yield from (("command", words) for words in shell_commands(block))
        elif language == "lines":
            cells = (cell for line in block.split("\n") for cell in re.split(r" {2,}", line.strip()) if cell)
            yield from (("line", form) for cell in cells for form in forms(filled(cell)))
        elif language == "yaml" and is_flow(block):
            yield "flow", flow(block)
    for match in CODE.finditer(FENCE.sub("", text)):
        code = " ".join(match[1].split()).replace("\\|", "|")
        first, _, rest = code.partition(" ")
        if first in COMMANDS and rest:
            yield from (("name" if named(words) else "command", words) for words in shell_commands(code))
        elif first == "-" and rest:
            yield "flow", flow(filled(code))
        elif first in verbs and rest:
            yield from (("line", form) for form in forms(filled(code)))


def run(cli, *arguments):
    process = subprocess.run([cli, *arguments], capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=60)
    return process.returncode, (process.stdout + process.stderr).strip()


def verbs_of(cli):
    """The words lines start with, from what `help` lists."""
    return {re.split(r"[ :]", form)[0] for form in helped(cli, "")[0]}


def problem(cli, kind, example):
    """What is wrong with `example`; nil when otto can read it."""
    if kind == "flow":
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "example.yaml"
            path.write_text(example)
            code, output = run(cli, "flow", "check", str(path))
    elif kind == "line":
        code, output = run(cli, "parse", "do", "-a", "Example", "--", example)
    else:
        code, output = run(cli, "parse", *example)
    if code == 0 or (kind == "name" and output.startswith("Error: Missing expected argument")):
        return None
    return output.split("\n")[0]


def shown(kind, example):
    """An example on one line: a command as it is typed, and a flow by its last step."""
    if kind in ("command", "name"):
        return shlex.join(["otto", *example])
    return example.strip().split("\n")[-1].strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--cli")
    parser.add_argument("--list", action="store_true")
    options = parser.parse_args()
    cli = options.cli
    if cli is None:
        build = ["swift", "build", "--show-bin-path"]
        cli = str(Path(subprocess.run(build, cwd=ROOT, capture_output=True, text=True, check=True).stdout.strip()) / "otto")
    verbs = verbs_of(cli)
    found = [(path, kind, example) for path in files() for kind, example in examples(path.read_text(), verbs)]
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        problems = list(pool.map(lambda each: problem(cli, each[1], each[2]), found))
    if options.list:
        print("\n".join(f"{path.relative_to(ROOT)}: {shown(kind, example)}" for path, kind, example in found))
    wrong = [(path, shown(kind, example), message) for (path, kind, example), message in zip(found, problems) if message]
    for path, example, message in wrong:
        print(f"{path.relative_to(ROOT)}: {example}\n    {message}")
    if wrong:
        sys.exit(f"{len(wrong)} of {len(found)} examples can't be read.")
    print(f"{len(found)} examples can be read.")


if __name__ == "__main__":
    main()
