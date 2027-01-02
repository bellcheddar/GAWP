# A kinase and its nucleotide, in PyMOL's words. Run by a GAWP script
# that says `load 1atp.pml`, which is what this file is a fixture for.
fetch 1atp
hide everything
show cartoon, polymer
color grey80, polymer
show sticks, resn ATP
color yellow, resn ATP and elem C
orient resn ATP
