# RDKit, vendored

GAWP links RDKit for three things it will not write itself: reading a SMILES
string, laying a molecular graph out flat, and embedding one in three
dimensions. What is here is enough for those and nothing else.

| | |
|---|---|
| version | 2025.03.6, arm64 |
| `lib/` | 22 dylibs, 8.6 MB, the transitive closure of what `CRDKitShim` calls (each with a version symlink beside it, so `lib/` lists 44 entries) |
| `include/` | 1,278 headers, 9.6 MB — the exact closure `clang -MM` reports for `shim.cpp`, RDKit's and Boost 1.82's together |
| licences | `LICENSE-RDKit.txt` (BSD 3-clause), `LICENSE-Boost.txt` (Boost 1.0) |

**Why vendored rather than found.** These came out of the anaconda install
on this machine, where they arrived as a dependency of the Python package.
`conda clean` would remove the package cache the headers came from, and the
build would stop working with no change to any file in this repository. 18
MB is a small price for a build that does not depend on another tool's
cache. Nothing was downloaded to produce this directory.

**Why these headers and no others.** The list is `clang -MM` on
`Sources/CRDKitShim/shim.cpp`, so it is exactly what the compiler opened —
not RDKit's public headers, and not Boost, both of which are far larger.
Adding an `#include` to the shim may need more: regenerate with

    clang++ -std=c++20 -MM Sources/CRDKitShim/shim.cpp \
        -IVendor/rdkit/include

and copy whatever it cannot find.

**The dylibs already name themselves `@rpath`**, and so do their
dependencies, which is why bundling them is a copy, an rpath and a
signature rather than a pass of `install_name_tool`. They declare a
minimum of macOS 11.1 against GAWP's 26.
