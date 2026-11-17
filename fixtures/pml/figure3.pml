# GRAMMAR.md §12.1 — the PyMOL original this must migrate from
fetch 1abc
hide everything
show cartoon, polymer
color grey80, polymer
set cartoon_transparency, 0.6
select lig, resn ATP
show sticks, lig
color yellow, lig and elem C
select site, byres (polymer within 4.5 of lig)
show sticks, site and not name C+N+O
color cyan, site and elem C
distance hb, lig, site, 3.5, mode=2
orient lig
ray 1200, 900
