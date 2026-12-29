import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class GraphicsPipelineContractTests(unittest.TestCase):
    def test_dxmt_builds_its_supported_d3d10_and_d3d11_frontends(self):
        build = (ROOT / 'scripts/build_madeira_components.sh').read_text(encoding='utf-8')
        self.assertIn('d3d11/d3d11.dll', build)
        self.assertIn('d3d10/d3d10core.dll', build)
        self.assertIn('winemetal/winemetal.dll', build)
        self.assertNotIn('d3d9/d3d9.dll', build)

    def test_d3d9_wined3d_is_required_for_arm64ec_and_wow64(self):
        bundle = (ROOT / 'scripts/verify_madeira_bundle.py').read_text(encoding='utf-8')
        self.assertIn('arm64ec-windows/d3d9.dll', bundle)
        self.assertIn('d3d9.dll', bundle)
        build = (ROOT / 'scripts/build_madeira_components.sh').read_text(encoding='utf-8')
        self.assertIn('d3d9.dll d3d11.dll dxgi.dll', build)

    def test_dxmt_shader_cache_and_gpu_sync_patches_are_in_the_build_series(self):
        series = (ROOT / 'patches/series.txt').read_text(encoding='utf-8')
        self.assertIn('dxmt-ios-cache-sync-reuse.patch', series)
        self.assertIn('dxmt-ios-event-poll-sleep.patch', series)
        self.assertIn('madeira-dxil-concurrent-cache.patch', series)

    def test_graphics_contract_documents_dependency_ownership_and_device_tests(self):
        contract = (ROOT / 'docs/GRAPHICS_PIPELINE.md').read_text(encoding='utf-8')
        self.assertIn('not a DXMT target', contract)
        self.assertIn('second iDeck-owned texture manager', contract)
        self.assertIn('Final validation still requires on-device tests', contract)


if __name__ == '__main__':
    unittest.main()
