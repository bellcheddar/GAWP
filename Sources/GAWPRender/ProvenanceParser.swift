import Foundation

/// Reads a GAWP SVG's `<metadata>` provenance block back out.
///
/// **XML, PARSED AS XML.** The first version of this scanned for
/// `<gawp:entry key="` and the closing tag, which works until a script
/// contains the string `</gawp:entry>` — and a GAWP script is arbitrary
/// text a user typed. `XMLParser` also unescapes the entities the writer
/// escaped, which a scanner would have had to repeat as a second copy of
/// `SVGCanvas.escape`'s table.
final class ProvenanceParser: NSObject, XMLParserDelegate {
    private var entries: [String: String] = [:]
    private var key: String?
    private var value = ""

    func parse(_ text: String) -> [String: String] {
        guard let data = text.data(using: .utf8) else { return [:] }
        let parser = XMLParser(data: data)
        parser.delegate = self
        // A figure whose XML is damaged yields what was read before the
        // damage rather than nothing: a recoverable script is worth more
        // than a clean failure, and `regenerate` checks for the script key
        // itself.
        parser.parse()
        return entries
    }

    func parser(_ parser: XMLParser, didStartElement name: String,
                namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String]) {
        guard name.hasSuffix("entry") else { return }
        key = attributes["key"]
        value = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard key != nil else { return }
        // APPENDED, NOT ASSIGNED. `XMLParser` delivers a long text node in
        // several callbacks, and a script is the longest thing in the file:
        // assigning here kept the LAST chunk of every multi-line script and
        // produced a figure that regenerated into its own final line.
        value += string
    }

    func parser(_ parser: XMLParser, didEndElement name: String,
                namespaceURI: String?, qualifiedName: String?) {
        guard name.hasSuffix("entry"), let k = key else { return }
        entries[k] = value
        key = nil
        value = ""
    }
}
