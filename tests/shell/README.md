# Shell script tests

[bats](https://github.com/bats-core/bats-core) tests for the shell scripts that this repository owns, in
`.github/scripts/`. They use no network: `gh` and `curl` are stubs. CI runs them on every pull request
(`.github/workflows/ci-shell-scripts.yml`).

## Rule

Every local script is a `.github/scripts/<script>.sh` and has a `tests/shell/<script>.bats`. A shell file in another
folder is linted but needs no test.

Scripts that `pantheon-scaffold` renders (listed in `.scaffold/manifest.json`) are not tested here. Their tests belong
in [pantheon-scaffold](https://github.com/pantheon-org/pantheon-scaffold), so change and test them there.

## Run them

The tests need `bats`, `git`, `jq` and `shellcheck`. `mise install` provides the pinned versions of all but `git`.

```bash
mise run test:shell                     # every test
mise run lint:shell                     # shellcheck, and that each local script has a test
bats tests/shell/label-release-pr.bats  # one script
bats -f 'prerelease' tests/shell        # tests whose name matches
```

## Add a test file

1. Start from `label-release-pr.bats`: `load test_helper`, then `common_setup`, in `setup`.
2. Stub each command that reaches the network. `common_setup` makes any `gh` or `curl` call fail until the
   test stubs it.
3. Cover the normal path and each call that can fail.
4. Break the script on purpose and check that a test fails. Then restore it.

`test_helper.bash` documents its helpers. It comes from `pantheon-scaffold`; here it also stubs
`curl` and clears the git variables of the caller.
