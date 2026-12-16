"""Check runtime eligibility without executing any cross-compiled programs."""
import unittest
from unittest.mock import patch

from host_arch import can_run_arch


class HostArchitectureTests(unittest.TestCase):
    def test_native_and_cross_targets(self):
        for system, machine, expected in [
            ("Darwin", "x86_64", (False, True)),
            ("Darwin", "arm64", (True, True)),
            ("Linux", "x86_64", (False, True)),
            ("Linux", "aarch64", (True, False)),
            ("Windows", "AMD64", (False, True)),
            ("Windows", "ARM64", (True, False)),
        ]:
            with self.subTest(system=system, machine=machine):
                with patch("host_arch.platform.system", return_value=system), patch(
                    "host_arch.platform.machine", return_value=machine
                ):
                    self.assertEqual(
                        tuple(can_run_arch(arch) for arch in ("arm64", "x86_64")),
                        expected,
                    )


if __name__ == "__main__":
    unittest.main()
