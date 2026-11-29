import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from support import ROOT, repo_text, patch_group


class StabilityJITLifecycleTests(unittest.TestCase):
    def test_getprocaddress_and_delay_load_native_for_pure_arm64(self):
        patch = (ROOT / "patches/madeira-arm64-getprocaddress-native.patch").read_text()
        self.assertIn("+static BOOL is_native_arm64_module( HMODULE module )", patch)
        self.assertIn("+        if (arm64ec_get_module_metadata( base ) || is_native_arm64_module( base ))", patch)
        self.assertIn("xlate_ios_jit_rev( __builtin_return_address( 0 ) )", patch)

    def test_unloaded_image_retires_its_anon_aliases_and_watchdog_is_safe(self):
        patch = (ROOT / "patches/madeira-jit-alias-lifecycle.patch").read_text()
        self.assertIn("+    if (view->protect & SEC_IMAGE) ios_jit_purge_image_aliases( view->base, view->size );", patch)
        self.assertIn("thread already exited (kr=%d): no sample", patch)
        self.assertIn("-                int kill_ret = pthread_kill(wine_pthread, 0);", patch)

    def test_patches_and_script_are_applied_and_hashed(self):
        fetch = repo_text("scripts/fetch_madeira_sources.sh")
        kit = repo_text("scripts/madeira_native_kit.py")
        for name in ("madeira-arm64-getprocaddress-native.patch", "madeira-jit-alias-lifecycle.patch"):
            self.assertEqual(patch_group(name), "native")
            self.assertIn(f'"patches/{name}"', kit)

    def test_opengl32_wow64_thunks_use_madeiras_patch(self):
        # 3.3.1: Madeira's patch, not the ULongToPtr-only script (Bully, wglCreateContext).
        fetch = repo_text("scripts/fetch_madeira_sources.sh")
        kit = repo_text("scripts/madeira_native_kit.py")
        patch = (ROOT / "patches/wine-opengl-winios.patch").read_text()
        self.assertEqual(patch_group("wine-opengl-winios.patch"), "wine")
        self.assertIn('"patches/wine-opengl-winios.patch"', kit)
        self.assertNotIn("apply_madeira_opengl32_wow_ptrs", fetch + kit)
        self.assertIn("grep -Fq 'ios_wow_host_ptr( params->ret )'", fetch)
        self.assertIn("+    params->ret = (UINT_PTR)wrap_wglCreateContext( teb, ULongToPtr(params->hDc), "
                      "ios_wow_host_ptr( params->ret ) );", patch)
        self.assertIn("+    TEB32 *teb32_ptr = ios_wow_host_ptr( teb32 );", patch)

    def test_session_cleanup_is_awaited_and_pool_defaults_to_560(self):
        coordinator = repo_text("iDeck/SystemCoordinator.swift")
        self.assertIn("func waitForSessionCleanup(timeout: TimeInterval = 5) -> Bool", coordinator)
        self.assertIn('"wineJITPool560Migrated"', coordinator)
        self.assertIn("return automaticSizeMB(default: 560)", repo_text("iDeck/MadeiraJIT/MadeiraWinePool.swift"))
        jit = repo_text("iDeck/MadeiraJIT/StikJITHelper.swift")
        self.assertIn("static var poolCountsAgainstFootprint = false", jit)
        self.assertNotIn('LogStore.shared.log("[no-footprint] pool applied=\\(exempt)"', jit)


if __name__ == "__main__":
    unittest.main()
