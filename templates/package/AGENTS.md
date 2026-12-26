# mypackage
An R package with one exported function, `slopes()`.

## Work on it
If `rig` is missing, run `bash setup.sh` first.

- Tests: `rig run -e 'devtools::test()'`
- After a change to roxygen comments: `rig run -e 'devtools::document()'`. Never edit `man/` or `NAMESPACE` by hand.
- A new package goes into `Imports` or `Suggests` of `DESCRIPTION`. Then run `bash setup.sh` again.
- Before you finish: `air format .`, `jarl check .`, `rig run -e 'devtools::check()'`
