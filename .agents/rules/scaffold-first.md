# Look at the scaffold first

This repository's CI, git hooks, linters and shared scripts are rendered by [pantheon-scaffold](https://github.com/pantheon-org/pantheon-scaffold). Before you add or change a workflow, a script under `.github/`, a git hook, a linter or another development tool, find out whether the scaffold already does it:

```bash
mise x -- pantheon-scaffold builtins
```

It lists every Builtin of the version this repository uses, what it does, whether it is on, and how to switch it on. Add `--json` to read it from a program.

1. **A Builtin does it and is off.** Switch it on in the scaffold config, as the list says, and render. Do not write your own.
2. **A Builtin does it and is on, but not the way you need.** Change its options, or amend it with a [Preset](https://github.com/pantheon-org/pantheon-scaffold/blob/main/docs/presets.md). Do not edit a rendered file: `check` fails on it.
3. **No Builtin does it, and another repository could use it.** Tell the person you work for, and propose it in an [issue on pantheon-scaffold](https://github.com/pantheon-org/pantheon-scaffold/issues), after searching for one that asks for the same. A newer release may also have it already.
4. **No Builtin does it, and only this repository needs it.** Write it here. Where the scaffold config has `localFiles`, list the file there with the reason.

Say in the pull request which of the four it was.

This file is rendered by the `scaffold-first` Builtin (`options.scaffoldFirst = true`). Change it there, not here: `check` fails when the copy drifts.
