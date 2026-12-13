import Testing
@testable import RobinMail

struct NameParserTests {
    @Test("Parse first last format")
    func firstLast() {
        let (name, confidence) = NameParser.parse(displayName: "Jane Doe", email: "jane@acme.com")
        #expect(name.firstName == "Jane")
        #expect(name.lastName == "Doe")
        #expect(confidence.level == .medium)
    }

    @Test("Parse last, first format")
    func lastCommaFirst() {
        let (name, confidence) = NameParser.parse(displayName: "Doe, Jane", email: "jane@acme.com")
        #expect(name.firstName == "Jane")
        #expect(name.lastName == "Doe")
        #expect(confidence.level == .medium)
    }

    @Test("Parse name with title")
    func withTitle() {
        let (name, _) = NameParser.parse(displayName: "Dr. Maria Garcia", email: "maria@example.com")
        #expect(name.firstName == "Maria")
        #expect(name.lastName == "Garcia")
        #expect(name.title == "Dr.")
    }

    @Test("Parse name with suffix")
    func withSuffix() {
        let (name, _) = NameParser.parse(displayName: "John Smith Jr.", email: "john@example.com")
        #expect(name.firstName == "John")
        #expect(name.lastName == "Smith")
        #expect(name.suffix == "Jr.")
    }

    @Test("Parse name with middle initial")
    func middleInitial() {
        let (name, _) = NameParser.parse(displayName: "John M. Smith", email: "john@example.com")
        #expect(name.firstName == "John")
        #expect(name.lastName == "Smith")
    }

    @Test("Parse single name")
    func singleName() {
        let (name, _) = NameParser.parse(displayName: "Jane", email: "jane@example.com")
        #expect(name.firstName == "Jane")
        #expect(name.lastName == "")
    }

    @Test("Infer name from email local part")
    func inferFromEmail() {
        let (name, confidence) = NameParser.parse(displayName: nil, email: "jane.doe@acme.com")
        #expect(name.firstName == "Jane")
        #expect(name.lastName == "Doe")
        #expect(confidence.level == .low)
    }

    @Test("Parse quoted display name")
    func quotedDisplayName() {
        let (name, _) = NameParser.parse(displayName: "\"Jane Doe\"", email: "jane@acme.com")
        #expect(name.firstName == "Jane")
        #expect(name.lastName == "Doe")
    }

    @Test("Empty display name infers from email")
    func emptyDisplayName() {
        let (name, confidence) = NameParser.parse(displayName: "", email: "unknown@acme.com")
        #expect(name.firstName == "Unknown")
        #expect(name.lastName == "")
        #expect(confidence.level == .low)
    }

    @Test("Unsplittable local part becomes firstName")
    func unsplittableLocalPart() {
        let (name, confidence) = NameParser.parse(displayName: nil, email: "johnsmith@example.com")
        #expect(name.firstName == "Johnsmith")
        #expect(name.lastName == "")
        #expect(confidence.level == .low)
    }
}
