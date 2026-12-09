# Repository development policy

`main` is the authoritative development branch. Direct commits and pushes are
permitted. Pull requests, reviews, status checks, DCO enforcement, and commit
signing are not required. Contributors should still use `git commit -s` for a
voluntary DCO sign-off.

Run relevant tests and builds, and investigate failures. CI reports failures
without blocking unrelated development. Do not publish an artifact whose own
build, packaging, integrity checks, or available required functional
verification confirmed it is broken or unusable. Release each verified platform
independently. Standard local macOS distributable builds require Developer ID signing,
accepted Apple notarization, stapling, and Gatekeeper verification. Missing
credentials fail clearly; there is no automatic unsigned fallback. Explicit
unsigned/sign-only modes remain development or diagnostic artifacts and must
not be described as notarized. Ordinary debug/test iteration does not require
notarization. Default notarized local packages disable automatic updates and
do not require update-key enrollment. Explicit `release_macos.sh --production`
retains every production update-trust check. Unsigned builds are not eligible
for automatic updates. Keep runtime update
signature checks and other application security controls intact.

Linux x64 and ARM64 direct-download releases are best-effort publications, not
professionally certified distributions. Build each with its supported toolchain,
package an AppImage, run available automated tests and packaging checks, and
verify the artifact is nonempty, has a valid header and architecture, and passes
SHA-256 verification. Run automated smoke tests when the runner supports them.
If runtime infrastructure is unavailable, skip that check, record the reason in
the release notes, and publish after the build, packaging, and basic integrity
checks pass. An optional test failure must be reported but does not alone block
publication. A confirmed broken, corrupt, or unusable artifact must not be
published. Never require a local Linux environment, manual Linux acceptance,
student or external verification, full functional testing without its required
environment, or completion of other platforms before publication.

Use these release classifications: **Build verified** means compilation,
packaging, and artifact integrity passed; **Automated runtime verified** means
automated execution and smoke tests passed; **Community testing pending** means
manual runtime testing has not occurred; **Known failure** means a specific
defect is confirmed. A Linux release may say **Build verified — community
testing pending**; never call that fully tested. Student and community testing
is post-publication quality assurance. Record feedback as GitHub Issues and fix
it in later releases without introducing a new release qualification gate.

Keep unresolved CI failures visible in the consolidated GitHub issue. Fix
regressions when practical, and record unrelated failures without creating a
new development gate. Never force-push or rewrite published history during
branch reconciliation.

## CI scheduling policy (owner update, 2026-11-07)

This section supersedes older instructions for automatic CI coverage and publication.

Hosted native CI runs once weekly on Thursday morning Pacific, and only for newly introduced version tags. Existing tags are baselined. The active workflow builds and packages supported Linux and Windows targets, performs basic final-package startup and integrity checks, and attaches successful direct-download artifacts to the matching existing release. It does not run macOS builds, full regression suites, automatic retries, or release creation. It never changes Latest or authenticated updater feeds. Windows ZIPs are best-effort manual downloads, clearly labeled unsigned; they may attach to matching published stable or prerelease tags after package startup and integrity checks. They are not automatic updates. Legacy workflows are retained but disabled. GitHub-managed security services remain separate. Runtime authentication, signature verification, and artifact-integrity safeguards must not be weakened. Local development and release verification requirements still apply before any separately authorized publication.

## Archived legacy automation

The former custom workflows are preserved, inactive, under `.github/workflow-archive/2026-11-08/`, with original paths and archive hashes recorded in its manifest; any retirement edit retains the original hash separately. This archive supersedes older descriptions of automatic builds, retries, reporting, and release publishing. Do not move them back to `.github/workflows/`, enable, or dispatch them without a new explicit owner instruction. GitHub-managed security services remain separate and enabled.

## Gemini code audits

When a Gemini code audit is called for, review code only. Use Gemini 4 Neon High (`gemini-4-neon-high`) first. Use Gemini 4 Hydrogen High (`gemini-4-hydrogen-high`) only when Neon is explicitly unavailable (for example, a model-specific access, capacity, or quota error). If neither can run, record the audit as incomplete; don't substitute another model or provider. Record the model actually used.

Never use Gemini 3.8 Flash High (`gemini-3.8-flash-high`) for a code audit, including manual invocations or fallback.

Use the installed read-only Antigravity review runner on the review host: `codex-review review --repo . --base <baseline-commit> --task-id <task-id> --requirements-file <requirements-file> --reviewer antigravity --fallback-reviewer none --model-profile gemini`. The runner selects Neon before Hydrogen; `--fallback-reviewer none` disables fallback to a different reviewer, not the Hydrogen model. This policy does not add a required review or CI gate.

## Copilot code audits

When a Copilot code audit is explicitly called for, start with Copilot Fusion Standard. If the selected model is explicitly unavailable, try MAI Code 2 Max, then Claude Sonnet 5.5, then Grok 4.7. Stop after a successful audit; if no approved model can run, record the audit as incomplete. Record the model actually used. A Copilot audit is code-only, does not replace a Gemini audit, and is not added to Gemini-only workflows.

Fusion routes models internally. If the audit runner cannot verify that Fusion excludes Gemini 3.8 Flash, treat Fusion as unavailable and proceed to MAI Code 2 Max without sending code to Fusion. Reject any audit that reports an unauthorized model.

Use the installed read-only Copilot review runner on the review host: `codex-review review --repo . --base <baseline-commit> --task-id <task-id> --requirements-file <requirements-file> --reviewer copilot --fallback-reviewer none`. The runner enforces the listed model order; `--fallback-reviewer none` prevents switching providers.
