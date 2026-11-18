# Recorded connector responses

Tier 0's acceptance criterion (`BUILD.md` 4.18) is that every connector
"pass offline tests against recorded fixtures" — so these files stand in for
the network, and `BUILD.md` R7 forbids a test from reaching it.

Each file is named `<connector-id>.<endpoint-id>.<accession>.<ext>` so a
`RecordedTransport` can resolve a request to a file by manifest alone, without
a per-test mapping that could drift from the manifests it is supposed to
exercise.

They are deliberately MINIMAL rather than real captures: a recorded response's
job here is to prove the connector resolves, the egress class is recorded and
the parse path runs. A full capture would make the repository large and would
test the remote service's content rather than GAWP's handling of it.
