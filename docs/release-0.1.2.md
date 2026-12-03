# 0.1.2 preview candidate

[Русский](release-0.1.2.ru.md)

This is the corrective release after 0.1.1. Publication is a separate action.

- Integer pow uses checked exponentiation by squaring, including extreme exponents.
- Range analysis handles multiplication by -1 and comparisons against maximum array lengths.
- File examples join temporary directories correctly, including spaces and TEMP fallback.
- Benchmark equality requires a baseline; correctness checks remain active under Python -O.
- GNU assembler comparisons accept equivalent NOPs only inside identified text alignment spans.
- Native CI covers Linux x86-64, Windows x86-64 and both macOS architectures.

Builds still use Bit's native ELF/Mach-O/PE writers. System libraries remain required.
No external build tools are needed by installed Bit programs. CI/test tools are development dependencies.

## Reproduce and package

POSIX: `sh bootstrap.sh` followed by `sh tests.sh`.
Windows: `./bootstrap.ps1` followed by `python tools/test_windows_local.py`.
The local Windows runner uses the same fixtures, variants and expected diagnostics
as the SSH runner. `--build-only` prepares a payload; `--prepared PATH` runs it on Windows.

From a clean source revision: `python3 tools/package_release.py`. It builds four
archives under build/release and writes SHA256SUMS and manifest.json with the source
commit. Archives have deterministic timestamps; build identity is embedded from that
revision in a temporary source copy. Checked-in sources are not modified.

CI uploads candidate artifacts only after all native jobs pass. It never creates a
public release. The owner publishes sources first, then any release/index metadata.
Interactive Windows desktop checks remain separate from headless CI.
