import unittest

from support import ROOT, repo_text


DXMT_REVISION = "759cc8db271a9096ae66b326b66ce7fdab9ee01d"


class MadeiraDXMTStage5RevisionTests(unittest.TestCase):
    def test_stage5_verifier_matches_madeira_03030_dxmt_gitlink(self):
        verifier = repo_text("scripts/verify_madeira_dxmt_stage5.py")
        builder = repo_text("scripts/build_madeira_components.sh")

        self.assertIn(f'SOURCE_REVISION = "{DXMT_REVISION}"', verifier)
        self.assertIn(
            f'--revision "${{IDECK_DXMT_REV:-{DXMT_REVISION}}}"',
            builder,
        )
        self.assertNotIn("IDECK_MADEIRA_REV:-f19336c12d44a7b64ec0af8f75cab0bdab47aa26", builder)


if __name__ == "__main__":
    unittest.main()
