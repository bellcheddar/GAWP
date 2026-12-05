# GAWP — Support

*GAWP is a protein structure viewer for macOS in which every figure is a script you can re-run.*

## Getting help

Questions, bug reports and feature requests are welcome by email at
[marc@marcdeller.com](mailto:marc@marcdeller.com). Please say which version of
GAWP and which version of macOS you are running — the version is shown under
**GAWP ▸ About GAWP**.

If you are reporting something GAWP drew incorrectly, the most useful thing you
can send is **the script**. Every figure GAWP makes can be regenerated from its
own statements, so a script plus the accession is usually enough to reproduce a
problem exactly. The script is also embedded in any PNG you export, so the
figure on its own is often enough.

## Common questions

### Does GAWP need an internet connection?

No. It opens and works fully with the network off, degrading only to what is
already on your Mac: bundled structures, your own files, and anything
previously fetched. **Air-Gap Mode** blocks network access entirely and records
every attempt, which is intended for machines where that has to be
demonstrable.

### Which files can it open?

mmCIF and BinaryCIF, legacy PDB (`.pdb` and `.ent`), and electron density maps
(CCP4, MRC and MTZ). It also reads the `.pml` and `.cxc` command files written
for two widely used viewers, and DCD trajectories.

Legacy PDB is read by column, as the format specifies, so alternate
conformations, insertion codes and the element column are all preserved — the
places a whitespace-splitting reader quietly gets wrong. GAWP checks its PDB
reader against the mmCIF of the same entry, atom for atom.

### Where does my data go?

Nowhere you have not asked it to go. GAWP makes read-only requests to public
structural-biology databases, sending an accession and nothing else, and it has
no analytics or telemetry of any kind. The
[privacy policy](https://gawp.mdeller.com/#privacy) sets out exactly which
hosts it can contact and what is sent to each.

### Can I use GAWP figures in a paper?

Yes. Figures are yours. GAWP embeds the script that produced a figure in the
exported file, so a reviewer or a colleague can regenerate it.

### Something looks wrong in a figure

GAWP is built to refuse rather than to guess: if it cannot draw what you asked
for, it should say so rather than drawing something else. If you see a figure
that looks plausible but wrong, that is a defect worth reporting, and the
script that produced it is the whole bug report.

## System requirements

macOS 26 or later, on any Mac with Apple silicon.
