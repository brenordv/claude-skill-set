# Repo lint

After editing any file in this repo, run `tools/lint-repo.ps1` (Windows) or `tools/lint-repo.sh`
once, before handing off, and fix the findings. A clean run prints `lint-repo: clean` and exits
0. A run with findings prints one line each, most of them shaped `file:line: [tag] message`, then
`lint-repo: findings above`, and exits 1. Four of its checks read markdown; the `[hidden]` check
reads every file git tracks, so a script, a case table, or a workflow file needs the run as much
as a `.md` file does. After editing either lint script, also run `tools/test-lint.ps1` or
`tools/test-lint.sh`. CI runs all four on every pull request and on pushes to `master`;
`tools/README.md` explains what they check and why.
