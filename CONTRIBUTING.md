# Contributing to FILLR

`main` accepts direct commits and pushes. Pull requests, reviews, passing
status checks, DCO enforcement, and cryptographic commit signing are not
required. Please use `git commit -s` to add a voluntary DCO sign-off.

Run the checks relevant to your change. The baseline is `cargo test --workspace
--locked`, `cargo fmt --all -- --check`, `cargo clippy --workspace
--all-targets --locked -- -D warnings`, and the Python update tests in
`script/`. Platform builds and native UI tests run in GitHub Actions. A failing
job stays visible and is tracked in the consolidated CI issue on `main`; it
does not prevent unrelated commits or pushes.

When the owner requests the full two-provider audit and a tagged release,
follow the [FILLR release audit loop](docs/release-audit.md).

Keep packages with failed builds, corrupt artifacts, or confirmed unusable
behavior out of releases. Publish verified direct downloads on the matching
version tag. Standard macOS distributables require Developer ID signing, Apple
Accepted notarization, stapling, and Gatekeeper verification. Weekly native
delivery attaches verified Linux and unsigned Windows downloads to matching
published releases. Authenticated updates use their established signed feed.

Linux x64 and ARM64 AppImages publish independently once compilation,
packaging, and artifact integrity pass. CI runs available automated tests and
smoke checks; missing display/session infrastructure skips the AppImage launch
check and is noted in the release. Optional test failures are reported without
blocking publication. Local, student, and community runtime testing is not an
acceptance gate. Community feedback after publication may become GitHub Issues.
See the Linux classification policy in [AGENTS.md](AGENTS.md).
