# FILLR release audit loop

Run this workflow when the owner requests the full Codex → Gemini → Codex →
Copilot → Codex sequence for a tagged release. Use [AGENTS.md](../AGENTS.md) for
model policy, the shared review budget, and package qualification.

## 1. Codex prepares and reviews the candidate

- Record the original HEAD, working-tree status including untracked files, one
  task ID, and the original requirements in a private directory outside the
  repository. Keep those values and the runner state directory for every stage.
- Check remote `main` and the intended version tag. Reconcile pending release
  changes with current remote `main` in an isolated checkout. Preserve published
  history and keep private working notes out of the release.
- Inventory the diff from the original baseline, including new tests and
  packaging code. Trace changed behavior through the app, FFI, and release
  entry points. Run baseline checks and resolve substantiated issues.

| Focus | Evidence to collect |
| --- | --- |
| Security | File identity and path containment before changing media, cancellation and recovery, packaged FFprobe provenance, updater signature and platform checks, and exact tag/commit and checksum binding for release assets. Use synthetic temporary fixtures. |
| Memory safety | Rust/C ABI ownership and free pairing, Swift and Qt worker lifetimes, FFmpeg and Core Foundation retain/release paths, Metal command completion, buffer sizes and strides, and cancellation and error cleanup. |
| Performance | Compare the same workload, architecture, and configuration before and after changes. Record scan and watcher latency, main-thread work, rendering throughput, and peak memory where applicable. Capture medians and tail latency for repeated measurements. |
| Native fit and finish | Check SwiftUI/AppKit and Qt accessibility names, localized values, focus and keyboard behavior, window lifecycle, scaling and appearance, and packaged startup on the relevant platforms. Record hardware or visual coverage that the screen-free audit could not establish. |

## 2. Gemini reviews the first snapshot

Use exact JSON path arrays for the code packets. Inventory the paths outside
each packet and cover them in Codex or in the complementary Copilot packet.
The installed runner has an inline size limit that includes source, diff,
original requirements, and test results. Pick a coherent scope that fits.
Only the primary Codex agent runs the installed reviewer. Keep the checkout
unchanged until the runner completes.

```sh
codex-review review --repo "$release_checkout" \
  --base "$original_head" --task-id "$task_id" \
  --state-dir "$review_state" --requirements-file "$requirements" \
  --review-paths-file "$gemini_paths" --inline-evidence \
  --reviewer antigravity --fallback-reviewer none --model-profile gemini \
  --test "$gemini_check"
```

The runner requests Gemini 4 Neon High. Gemini 4 Hydrogen High is the only
fallback, and requires an explicit model access, selection, quota, or capacity
failure. The runner handles that decision. Each `--test` is one command
without shell operators. Choose commands that can run with the packet's files
in a clean snapshot. Omit `--test` if there is no meaningful self-contained
check and record that snapshot validation was skipped. Run SDK, cached
dependency, hardware, and package checks separately and identify who ran them.

Read `result.json`, `review.md`, and `tests.json` in the returned run directory.
Record the exact paths, source and supplied-packet hashes, validation status,
requested profile, CLI selection, and provider identity if recorded. Reject
conflicting identities and treat partial coverage as incomplete. The selected
Gemini model may be the only attribution the provider exposes.

## 3. Codex assesses and fixes

Keep every finding, including substantiated findings from an incomplete
report. Verify each against the code and ordinary entry point, record the
disposition and evidence, fix supported findings, and rerun affected checks.
Keep the previous report attached to its original hashes. When a report is
unavailable, record the reason and proceed with the authorized work.

## 4. Copilot reviews the updated snapshot

Use a fresh invocation with the same original requirements, baseline, task ID,
and state directory. Cover the highest-risk remaining changes and the paths
touched by Gemini follow-up where the packet permits.

```sh
codex-review review --repo "$release_checkout" \
  --base "$original_head" --task-id "$task_id" \
  --state-dir "$review_state" --requirements-file "$requirements" \
  --review-paths-file "$copilot_paths" --inline-evidence \
  --reviewer copilot --fallback-reviewer none \
  --test "$copilot_check"
```

The runner uses Fusion Standard only if it can verify that Gemini 3.8 Flash is
excluded. Its approved fallback order is MAI Code 2 Max, Claude Sonnet 5.5,
then Grok 4.7. Verify the terminal report, exact model attribution, source
hashes, and coverage. Review limits and outcomes are shared across providers.
Repeat an external audit only when a concrete coverage need justifies it and
the task still has capacity.

## 5. Codex verifies and publishes

Assess and fix Copilot findings, perform a final pass on the resulting diff,
and record the final Git commit and tree separately from reviewer snapshots.
Run the checks applicable to the candidate. From a complete checkout:

```sh
cargo fmt --all -- --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test --workspace --locked
cargo build --workspace --release --locked
python3 -m unittest discover -s script
python3 -m unittest discover -s .github/scripts
python3 script/check_updater_snapshot.py
python3 script/version.py --check --tag "$tag"
git diff --check "$original_head"
```

- On macOS, build the pinned native FFmpeg dependencies and Rust core before
  running `swift test --package-path native/macos`. Build the manual-download
  universal ZIP with `./script/release_macos.sh` and the existing Developer ID
  and notary profile. Require Apple Accepted status, stapling, both
  architectures, and signature and Gatekeeper checks on the app extracted from
  the final ZIP. Compute and verify its SHA-256.
- Verify each platform independently. Linux AppImages require the supported
  toolchain, packaging, architecture and integrity checks, and automated smoke
  checks where possible. Record environmental skips and community testing
  status. Windows x64 and ARM64 ZIPs require package startup and integrity
  checks and carry an unsigned manual-download label. With only a Mac host,
  report these builds as pending until the existing Thursday Pacific workflow
  publishes and verifies them on the same release.
- With release authorization, commit reviewed source with a voluntary DCO
  sign-off, recheck remote `main` and tag availability, and push the commit and
  matching annotated `vVERSION` tag without rewriting history. Create or
  reconcile the GitHub Release against that exact tag. Publish manual
  downloads as a prerelease with Latest unchanged. Name the Mac asset
  `FILLR-VERSION-macos-universal-notarized.zip` and attach its checksum. Leave
  authenticated feeds and archived workflows untouched.
- Query GitHub after publication. Verify that the tag resolves to the tested
  commit and that the release lists the expected assets. Download and hash
  each uploaded asset, or compare GitHub's reported digest against the
  recorded local checksum. Include the release URL, per-platform status,
  actual checks, audit attribution, findings, and outstanding verification
  in the handoff. Reports and checks remain diagnostic. Withhold any package
  with confirmed build, integrity, or required functional failures.
