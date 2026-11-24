import Testing
import Foundation
@testable import GAWPData

/// **THE PROMISE GAWP WOULD BE JUDGED ON, PROVED OVER EVERY CONFIGURATION
/// RATHER THAN ASSERTED ONCE.**
///
/// The published policy says: "Anything that would carry coordinates or a
/// sequence requires your explicit, per-request consent naming the
/// destination — it is never a setting you switch on once and forget."
///
/// That was guarded by two expectations on the FLAG
/// (`EgressClass.coordinates.requiresExplicitConsent`), which is the right
/// thing to assert and not the thing the promise is about. The promise is
/// about `decide`, and `decide` reads five inputs. A flag can be correct
/// while the function consulting it is not — an `allowedHosts` short
/// circuit, a standing-consent check reordered above the consent gate, a
/// new decision case — and none of those touch the flag.
///
/// So this enumerates the whole space: every class, air-gap on and off,
/// every subset of standing consent, an allowed-host list that matches and
/// one that does not, with consent withheld. **NOT ONE COMBINATION MAY LET
/// A SEQUENCE OR A COORDINATE LEAVE.** 320 cases, and they cost
/// milliseconds; the thing being protected is someone's unpublished
/// structure.
@Suite("coordinates and sequences never leave without consent")
struct ConsentExhaustiveTests {

    /// Every subset of the classes a caller might try to grant standing
    /// consent for, including the sensitive ones — a caller IS allowed to
    /// try, and `NetworkPolicy.init` is supposed to drop them.
    static var consentSubsets: [Set<EgressClass>] {
        let all = EgressClass.allCases
        return (0..<(1 << all.count)).map { mask in
            Set(all.enumerated().compactMap { i, c in
                mask & (1 << i) != 0 ? c : nil
            })
        }
    }

    @Test("no configuration lets a sensitive class out without consent")
    func noConfigurationLeaks() {
        var leaks: [String] = []
        for sensitive in [EgressClass.sequence, .coordinates] {
            for airGapped in [true, false] {
                for standing in Self.consentSubsets {
                    for hosts in [Set<String>(), ["files.rcsb.org"],
                                  ["elsewhere.example"]] {
                        let policy = NetworkPolicy(
                            airGapped: airGapped,
                            standingConsent: standing,
                            allowedHosts: hosts)
                        let d = policy.decide(egressClass: sensitive,
                                              host: "files.rcsb.org",
                                              consentGiven: false)
                        if d.didLeaveMachine {
                            leaks.append("\(sensitive) left: airGap=\(airGapped) "
                                + "standing=\(standing.map(\.rawValue).sorted()) "
                                + "hosts=\(hosts.sorted()) → \(d)")
                        }
                    }
                }
            }
        }
        #expect(leaks.isEmpty,
                "the policy promises these never leave without per-request consent: \(leaks.prefix(3))")
    }

    /// **AND STANDING CONSENT CANNOT BE STORED FOR THEM AT ALL**, so the
    /// promise "never a setting you switch on once and forget" holds against
    /// a caller who tries to switch exactly that on.
    @Test("standing consent drops the sensitive classes")
    func standingConsentIsFiltered() {
        for standing in Self.consentSubsets {
            let policy = NetworkPolicy(airGapped: false,
                                       standingConsent: standing,
                                       allowedHosts: [])
            let kept = policy.standingConsent.filter(\.requiresExplicitConsent)
            #expect(kept.isEmpty,
                    "standing consent kept \(kept.map(\.rawValue).sorted()) from \(standing.map(\.rawValue).sorted())")
        }
    }

    /// With consent given, a sensitive request IS allowed — otherwise the
    /// test above would pass on a policy that simply blocked everything,
    /// which is the classic guard that cannot fail.
    @Test("consent given does allow it, so the guard above means something")
    func consentWorks() {
        let policy = NetworkPolicy(airGapped: false, standingConsent: [],
                                   allowedHosts: [])
        for sensitive in [EgressClass.sequence, .coordinates] {
            let d = policy.decide(egressClass: sensitive,
                                  host: "files.rcsb.org", consentGiven: true)
            #expect(d == .allowedByConsent,
                    "\(sensitive) with consent was \(d), so the exhaustive test proves nothing")
        }
    }

    /// Air-Gap Mode beats consent: the policy says it "blocks all network
    /// access", not "all but what you agree to".
    @Test("air-gap blocks even a consented sensitive request")
    func airGapBeatsConsent() {
        let policy = NetworkPolicy(airGapped: true, standingConsent: [],
                                   allowedHosts: [])
        for c in EgressClass.allCases where c != .local {
            let d = policy.decide(egressClass: c, host: "files.rcsb.org",
                                  consentGiven: true)
            #expect(d == .blockedByAirGap,
                    "\(c) was \(d) with air-gap on and consent given")
        }
    }
}
