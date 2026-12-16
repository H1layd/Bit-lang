"""Architecture checks for tests that build both native and cross targets."""
import platform


def can_run_arch(arch):
    """macOS arm64 test runners have Rosetta; Intel macOS cannot run arm64."""
    machine = platform.machine().lower()
    host = {"amd64": "x86_64", "aarch64": "arm64"}.get(machine, machine)
    return arch == host or (
        platform.system() == "Darwin" and host == "arm64" and arch == "x86_64"
    )
