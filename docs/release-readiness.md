# Release readiness

[Русский](release-readiness.ru.md)

Bit is an early preview. A stable GitHub Release is the distribution channel
for a tested preview, not a promise of production readiness or fixed interfaces.
The checklists below are requirements, not a record of passing results.

## Gate the exact commit

1. Choose a clean commit. Record its full SHA, the version in
   [`release.bit`](../release.bit), and the matching tag name `vX.Y.Z`. Make sure the
   English and Russian notes describe what is implemented, and mark anything
   deferred. Do not move a published tag to a different commit.
2. In [Native checks](../.github/workflows/check.yml), require green native
   source jobs for macOS ARM64, macOS x86-64, Linux x86-64 and Windows x86-64 at
   **that exact SHA**. Check the run's head commit and individual job results.
   These jobs must cover two matching self-builds, regressions and the available
   installation/update paths. Cross-building or running Intel under Rosetta does
   not replace the native Intel job. A red, skipped or cancelled required job
   blocks release; an earlier green run does not cover new commits.
3. Require the packages job and **all four native packaged archive smoke jobs**
   at that SHA. A `release-candidate` artifact can exist before its archive
   checks finish. Verify the jobs used the intended archive and ran on the
   expected native CPU; test identity, normal compilation and execution, the
   matching sources for `bitc plus`, and refusal without replacing the compiler
   on checksum failure. A green source run or a downloaded archive is not
   evidence of a green archive smoke.
4. Record the run link, full source SHA, target results and artifact checksum
   list with the release notes. Verify the planned tag resolves to that SHA.
   Keep the previous known-good assets and a copy of the compiler and matching
   source snapshot for recovery. Confirm the [security policy](../SECURITY.md)
   only advertises working channels; test the UI from a non-admin account before
   saying private reporting is enabled.

## Package and publish

Prefer the artifact from the exact gated run; never combine outputs from
different builds. To prepare or verify assets independently, bootstrap the same
clean checkout, set a new or empty output directory, then run:

```sh
python3 tools/package_release.py --tag vX.Y.Z --output build/release
python3 tools/test_package_release.py --packages build/release --smoke-installer
```

Replace `vX.Y.Z` with the version in `release.bit`. The packager only reads
tracked inputs from the selected commit, includes the exact SHA in the
binaries, and does not create a tag or publish anything. The local installer
smoke only proves the exercised host; it is not the four-platform release gate.

Upload the complete verified bundle together: the four user archives, the
four raw `bitc-<target>` assets (Windows ends in `.exe`), `bit-sources.tar.gz`,
`install.sh`, `bit-release-v1.txt`, `manifest.json` and `SHA256SUMS`. Stage the
matching tag and assets in a draft if needed; only publish once the exact-commit
gates pass and approved publication is intended. Drafts and prereleases do not
serve the stable channel. After publication, check that a clean client sees the
correct stable tag, commit and manifest digest; run install/upgrade and a small
program with a fresh `BIT_HOME` on each supported platform. Keep platform and
minimum-library claims separate from what the actual runners exercised.

## Recovery and provenance

A failed validation or self-build is intended to leave the working compiler in
place. If a faulty release was already installed, stop concurrent updates.
Verify the previous executable via `--version --verbose`; keep the current
binary and its diagnostic output, then restore the known-good
`bitc.old` (`bitc.old.exe` on Windows) or a previously verified archive. On
Windows, exit running compiler processes before file replacement. If there is
no valid backup, obtain a trusted pinned archive rather than running the moving
latest installer again. Keep the source snapshot for the restored SHA; a
binary rollback does not roll back project dependencies or plugin changes.
See [CLI installation](cli.md#installing-and-updating) and [plugin sources](plugins.md).
For a faulty public release, notify affected users of the known-good version and
publish a corrected release with a new version after running the same gates.
Changing assets or reusing a tag is not a substitute for rollback.

The installer and native updater check the tag's commit and the
`bit-release-v1.txt` digest supplied by GitHub, then verify the relevant binary
and compiler inputs. The manifest, `SHA256SUMS`, and CI evidence detect
mismatches against trusted metadata and record what was checked. They **do not**
independently authenticate the maintainer, defend against a compromised GitHub
publishing account, or constitute a developer signature or build attestation.
The downloaded shell installer is code; obtain it only from the trusted
repository and do not treat its self-reported checks as independent verification.

Historical measurements are in the [0.1.3 notes](release-0.1.3.md) and
[performance log](performance.md); they do not certify 0.2.0. For current
limitations see the [README](../README.md#limits-to-know-before-writing-a-project)
and the [target matrix](cli.md#target-matrix).
