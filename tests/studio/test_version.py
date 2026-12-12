from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "ext-kit/werkzeuge"))
from kit.common import version_tuple


class VersionOrder(unittest.TestCase):
    def test_the_1_0_line_is_newer_than_every_5_5(self):
        self.assertGreater(version_tuple("1.0.0-dev"), version_tuple("5.5.12"))
        self.assertGreater(version_tuple("1.0.0"), version_tuple("5.5.3"))
        self.assertGreater(version_tuple("1.0.0-beta1"), version_tuple("5.5.15"))
        self.assertGreater(version_tuple("5.5.12"), version_tuple("5.5.3"))


if __name__ == "__main__":
    unittest.main()
