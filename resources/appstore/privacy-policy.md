# GAWP — Privacy Policy

*Last updated: 14 December 2026. Applies to GAWP for macOS, version 1.100.*

## The short version

GAWP collects nothing about you. There is no account, no analytics, no
crash reporting, no advertising identifier and no telemetry of any kind.
Your structures, scripts and figures stay on your Mac unless you ask for a
file to be fetched, and you can turn networking off entirely.

## What GAWP sends, and when

GAWP talks to public structural-biology databases, and only to fetch data you
have asked for by name. Every request is a **read** — an HTTP `GET` — to one
of these hosts:

| Host | What it is | What is sent |
|---|---|---|
| `files.rcsb.org` | RCSB PDB coordinate files and the Chemical Component Dictionary | an accession, e.g. `1UBQ` |
| `models.rcsb.org` | RCSB Model Server (BinaryCIF) | an accession |
| `search.rcsb.org` | RCSB search, for `load` completions | the characters typed so far |
| `www.ebi.ac.uk` | PDBe SIFTS residue mappings, and Pfam domains through InterPro | an accession |
| `rest.uniprot.org` | UniProt entries | an accession |
| `klifs.net` | KLIFS kinase pocket numbering and conformation | an accession |
| `gpcrdb.org` | GPCRdb generic numbering and transmembrane segments | a protein name, e.g. `adrb2_human` |
| `alphafold.ebi.ac.uk` | AlphaFold DB predicted models | a UniProt accession |
| `ftp.ebi.ac.uk` | EMDB electron density maps | an accession |

**What is sent is the identifier, not your data.** Requesting `1UBQ` tells
RCSB that someone asked for ubiquitin. It does not send your coordinates,
your sequences, your scripts, your figures or anything about your Mac. GAWP
sends the same fixed client name on every request, `GAWP/1.0`, which names
the program and not you: never your name, your email address, your machine or
its operating system. GAWP makes no `POST` requests at all — there is no code
path that uploads anything.

These services have their own privacy policies and will see your IP address,
as any web request does. GAWP has no control over and no visibility into what
they log.

## Your own files never leave

Structures you open from disk are read locally and stay local. Figures you
export are written where you choose. Scripts stay in your documents. Nothing
you create is transmitted anywhere, and there is no "cloud sync", no backup
service and no sharing feature that could move it.

## Consent, and how it is enforced

GAWP classifies every possible outbound request by what it would carry. By
default it will make requests that carry only **an accession or a search
prefix**, and nothing more. Anything that would carry coordinates or a
sequence requires your explicit, per-request consent naming the destination —
it is never a setting you switch on once and forget.

**Air-Gap Mode** blocks all network access. With it on, GAWP works entirely
from what is already on your Mac: bundled structures, your own files and
anything previously cached. No request is made, and the attempt is still
recorded so you can audit it.

## The egress ledger

Every request GAWP considers — made, refused, or blocked by Air-Gap Mode — is
written to a ledger on your Mac, recording the time, the host, the path, what
class of data it would have carried, how many bytes, and the decision taken.
The ledger exists so you can prove to yourself, or to a collaborator or an
IRB, what did and did not leave the machine. **It is stored locally and is
never transmitted.**

## What is stored on your Mac

Inside GAWP's sandbox container:

- **A content cache** of files fetched from the databases above, so the same
  structure is not downloaded twice and so GAWP works offline.
- **Preferences**, such as your theme and whether Air-Gap Mode is on.
- **The egress ledger** described above.

Deleting the app removes its container and everything in it. Nothing is kept
anywhere else.

## Children

GAWP is a scientific tool and is not directed at children. It collects no
personal information from anyone, of any age.

## Changes

Material changes to this policy will be published here and noted in the app's
release notes.

## Contact

Questions about this policy, or about what GAWP does with data, can be sent
to the support address listed on the app's App Store page.
