import pathlib
import shutil
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]


def additions(name):
    return '\n'.join(line[1:] for line in (ROOT / 'patches' / name).read_text().splitlines()
                     if line.startswith('+') and not line.startswith('+++'))


class FEXMemoryFixesTests(unittest.TestCase):
    def run_c(self, source):
        cc = shutil.which('cc')
        if not cc:
            self.skipTest('C compiler unavailable')
        with tempfile.TemporaryDirectory() as directory:
            src = pathlib.Path(directory) / 'test.c'
            exe = pathlib.Path(directory) / 'test'
            src.write_text(source)
            subprocess.run([cc, '-std=c11', '-Wall', '-Wextra', '-Werror', str(src), '-o', str(exe)], check=True)
            subprocess.run([str(exe)], check=True)

    def test_disjoint_layerkit_bands_do_not_exclude_the_gap(self):
        code = additions('madeira-layerkit-contiguous-range.patch')
        block = code[code.index('        if (n)'):code.index('        dprintf')]
        self.run_c('''
#include <assert.h>
#include <stdint.h>
typedef uint64_t mach_vm_address_t;
static uint64_t ios_layerkit_lo, ios_layerkit_hi;
static void select_band(uint64_t *got, unsigned n) {
    uint64_t lo = 0, hi = 0;
''' + block + '''
}
#define CHUNK (256ULL << 20)
int main(void) {
    uint64_t disjoint[] = {0x7700000000ULL, 0x140000000ULL, 0x130000000ULL};
    select_band(disjoint, 3);
    assert(ios_layerkit_lo == 0x130000000ULL && ios_layerkit_hi == 0x150000000ULL);
    ios_layerkit_lo = ios_layerkit_hi = 0;
    select_band(disjoint, 0); assert(!ios_layerkit_lo && !ios_layerkit_hi);
    uint64_t single[] = {0x7c00000000ULL};
    select_band(single, 1); assert(ios_layerkit_hi - ios_layerkit_lo == CHUNK);
    uint64_t later[] = {0x100000000ULL};
    select_band(later, 1); assert(ios_layerkit_lo == single[0]);
}
''')


if __name__ == '__main__':
    unittest.main()
