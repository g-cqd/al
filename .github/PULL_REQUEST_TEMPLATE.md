## Summary

<!-- What changed and why? Link related issues or docs/SOUNDNESS_RECORD.md entries where applicable. -->

## Verification Checklist

- [ ] `./build/al format --check` & `./build/al lint` pass with `0` violations
- [ ] Every modified/added `.al` file is `<= 500` lines (`0` `file_length` suppressions)
- [ ] Relevant `./build/al verify --auto` and `./build/al test --auto` suites pass
- [ ] `bash scripts/gate.sh` (or targeted gate steps) passed locally
- [ ] Updated docs (`docs/SOUNDNESS_RECORD.md`, `CHANGELOG.md`, or `docs-site/`) where applicable
