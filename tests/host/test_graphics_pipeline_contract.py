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
        self.assertIn('"d3d9.dll", "d3d11.dll", "dxgi.dll"', bundle)
        self.assertIn('arm64ec-windows/d3d9.dll', bundle)

    def test_dxmt_shader_cache_and_gpu_sync_patches_are_in_the_build_series(self):
        series = (ROOT / 'patches/series.txt').read_text(encoding='utf-8')
        self.assertIn('dxmt-ios-cache-sync-reuse.patch', series)
        self.assertIn('dxmt-ios-event-poll-sleep.patch', series)
        self.assertIn('madeira-dxil-concurrent-cache.patch', series)

    def test_dxmt_pipeline_archive_covers_render_and_compute_pipelines(self):
        patch = (ROOT / "patches/dxmt-ios-cache-sync-reuse.patch").read_text(encoding="utf-8")
        self.assertIn("newRenderPipelineState(info, err)", patch)
        self.assertIn("newComputePipelineState(info, err)", patch)
        self.assertIn("binary_archives_for_lookup", patch)
        self.assertIn("DXMT_PIPELINE_ARCHIVE", patch)
        self.assertIn("d9_shader_cache().noteWritten()", patch)

    def test_gpu_sync_and_memory_retirement_remain_fence_safe(self):
        patch = (ROOT / "patches/dxmt-ios-cache-sync-reuse.patch").read_text(encoding="utf-8")
        self.assertIn("cpu_coherent.waitFor(seq,", patch)
        self.assertIn("futex::have_timed_address_wait()", patch)
        self.assertIn("env::iosMemoryPressure()", patch)
        self.assertIn("fifo.front().will_free_at <= coherent_seq_id", patch)
        self.assertIn("noteWritten()", patch)

    def test_graphics_contract_documents_dependency_ownership_and_device_tests(self):
        contract = (ROOT / 'docs/GRAPHICS_PIPELINE.md').read_text(encoding='utf-8')
        self.assertIn('not a DXMT target', contract)
        self.assertIn('second iDeck-owned texture manager', contract)
        self.assertIn('Final validation still requires on-device tests', contract)


if __name__ == '__main__':
    unittest.main()