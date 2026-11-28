/* d3d9on12.dll: Direct3D 9 on top of Direct3D 12. The 9-on-12 layer itself is not
 * there, so the creators hand out the ordinary Direct3D 9 object from d3d9.dll (DXMT
 * renders it on Metal): Windows does the same when no override asks for a specific
 * D3D12 device. Before, they answered "not available" and a game that only knows
 * this path had no Direct3D 9 at all. */
#define EXPORT __declspec(dllexport)
#define D3DERR_NOTAVAILABLE ((long)0x8876086A)

/* No import table (these stand-ins import nothing): kernel32's LoadLibraryA and
 * GetProcAddress are found through the PEB's loaded-module list and its export table. */
typedef void *(__stdcall *LoadLibraryAFn)(const char *);

struct unicode { unsigned short len, max; unsigned short *buf; };
struct list { struct list *next, *prev; };
struct ldr_entry {               /* LDR_DATA_TABLE_ENTRY, from InMemoryOrderLinks on */
    struct list in_memory;
    struct list in_init;
    void *base, *entry;
    unsigned long size;
    struct unicode full, name;
};

static void *peb(void)
{
    void *p;
#if defined(__x86_64__)
    __asm__ ("movq %%gs:0x60, %0" : "=r"(p));
#else
    __asm__ ("movl %%fs:0x30, %0" : "=r"(p));
#endif
    return p;
}

static int same_name(const struct unicode *u, const char *ascii)
{
    unsigned i, n = u->len / 2;
    for (i = 0; i < n; i++) {
        unsigned short c = u->buf[i];
        if (c >= 'A' && c <= 'Z') c += 32;
        if (!ascii[i] || c != (unsigned char)ascii[i]) return 0;
    }
    return !ascii[n];
}

static void *module_named(const char *name)
{
    char *ldr = *(char **)((char *)peb() + (sizeof(void *) == 8 ? 0x18 : 0x0c));
    struct list *head = (struct list *)(ldr + (sizeof(void *) == 8 ? 0x20 : 0x14)), *l;
    for (l = head->next; l && l != head; l = l->next) {
        struct ldr_entry *e = (struct ldr_entry *)l;
        if (e->name.buf && same_name(&e->name, name)) return e->base;
    }
    return 0;
}

static int same_string(const char *a, const char *b)
{
    while (*a && *a == *b) { a++; b++; }
    return *a == *b;
}

static void *export_of(void *module, const char *name)
{
    unsigned char *base = module;
    unsigned pe = *(unsigned *)(base + 0x3c), dir, dir_size, i;
    unsigned *names, *functions;
    unsigned short *ordinals;
    if (!module) return 0;
    dir = *(unsigned *)(base + pe + (sizeof(void *) == 8 ? 0x88 : 0x78));
    dir_size = *(unsigned *)(base + pe + (sizeof(void *) == 8 ? 0x8c : 0x7c));
    if (!dir) return 0;
    names = (unsigned *)(base + *(unsigned *)(base + dir + 0x20));
    ordinals = (unsigned short *)(base + *(unsigned *)(base + dir + 0x24));
    functions = (unsigned *)(base + *(unsigned *)(base + dir + 0x1c));
    for (i = 0; i < *(unsigned *)(base + dir + 0x18); i++)
        if (same_string((const char *)(base + names[i]), name)) {
            unsigned rva = functions[ordinals[i]];
            /* A forwarder ("KERNELBASE.LoadLibraryA") is a string inside the export table. */
            return rva >= dir && rva < dir + dir_size ? 0 : base + rva;
        }
    return 0;
}

typedef void *(__stdcall *Create9)(unsigned int);
typedef long (__stdcall *Create9Ex)(unsigned int, void **);

static void *d3d9_export(const char *name)
{
    static void *d3d9;
    if (!d3d9) {
        /* Wine's kernel32 forwards LoadLibraryA to kernelbase. */
        LoadLibraryAFn load = (LoadLibraryAFn)export_of(module_named("kernelbase.dll"), "LoadLibraryA");
        if (!load) load = (LoadLibraryAFn)export_of(module_named("kernel32.dll"), "LoadLibraryA");
        if (load) d3d9 = load("d3d9.dll");
    }
    return d3d9 ? export_of(d3d9, name) : 0;
}

EXPORT void *__stdcall Direct3DCreate9On12(unsigned int sdk_version, void *overrides, unsigned int count)
{
    Create9 create = (Create9)d3d9_export("Direct3DCreate9");
    (void)overrides; (void)count;
    return create ? create(sdk_version) : 0;
}

EXPORT long __stdcall Direct3DCreate9On12Ex(unsigned int sdk_version, void *overrides, unsigned int count, void **out)
{
    Create9Ex create = (Create9Ex)d3d9_export("Direct3DCreate9Ex");
    (void)overrides; (void)count;
    if (out) *out = 0;
    if (!out) return D3DERR_NOTAVAILABLE;
    return create ? create(sdk_version, out) : D3DERR_NOTAVAILABLE;
}
