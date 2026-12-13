#!/usr/bin/env swift
// generate_test_emails.swift
// Generates 10,000 realistic .eml test files for RobinMail testing.
//
// Usage: swift Scripts/generate_test_emails.swift [output_dir]
// Default output: TestEmails/ in the project root

import Foundation

let outputDir: URL
if CommandLine.arguments.count > 1 {
    outputDir = URL(fileURLWithPath: CommandLine.arguments[1])
} else {
    outputDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent("TestEmails")
}

try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

// MARK: - Name Data

let firstNames = [
    "James", "Mary", "Robert", "Patricia", "John", "Jennifer", "Michael", "Linda",
    "David", "Elizabeth", "William", "Barbara", "Richard", "Susan", "Joseph", "Jessica",
    "Thomas", "Sarah", "Charles", "Karen", "Christopher", "Lisa", "Daniel", "Nancy",
    "Matthew", "Betty", "Anthony", "Margaret", "Mark", "Sandra", "Donald", "Ashley",
    "Steven", "Kimberly", "Paul", "Emily", "Andrew", "Donna", "Joshua", "Michelle",
    "Kenneth", "Carol", "Kevin", "Amanda", "Brian", "Dorothy", "George", "Melissa",
    "Timothy", "Deborah", "Peter", "Stephanie", "Edward", "Rebecca", "Ronald", "Sharon",
    "Jason", "Laura", "Jeffrey", "Cynthia", "Ryan", "Kathleen", "Jacob", "Amy",
    "Alexander", "Angela", "Nicholas", "Shirley", "Tyler", "Anna", "Dylan", "Brenda",
    // Dutch names
    "Jan", "Pieter", "Kees", "Willem", "Henk", "Joost", "Bas", "Sander",
    "Marieke", "Annemarie", "Femke", "Liesbeth", "Ingrid", "Monique", "Anouk", "Fleur",
    // German names
    "Hans", "Klaus", "Wolfgang", "Stefan", "Juergen", "Andreas", "Markus", "Matthias",
    "Sabine", "Monika", "Petra", "Claudia", "Ursula", "Heike", "Birgit", "Andrea",
    // French names
    "Pierre", "Jean", "Philippe", "Francois", "Laurent", "Thierry", "Nicolas", "Christophe",
    "Marie", "Sophie", "Isabelle", "Nathalie", "Catherine", "Veronique", "Sylvie", "Valerie",
]

let lastNames = [
    "Smith", "Johnson", "Williams", "Brown", "Jones", "Garcia", "Miller", "Davis",
    "Rodriguez", "Martinez", "Hernandez", "Lopez", "Gonzalez", "Wilson", "Anderson",
    "Thomas", "Taylor", "Moore", "Jackson", "Martin", "Lee", "Perez", "Thompson",
    "White", "Harris", "Sanchez", "Clark", "Ramirez", "Lewis", "Robinson", "Walker",
    "Young", "Allen", "King", "Wright", "Scott", "Torres", "Hill", "Green",
    "Adams", "Baker", "Nelson", "Carter", "Mitchell", "Roberts", "Turner", "Phillips",
    "Campbell", "Parker", "Evans", "Edwards", "Collins", "Stewart", "Morris", "Murphy",
    // Dutch names
    "de Vries", "van Dijk", "van den Berg", "Bakker", "Janssen", "Visser", "Smit",
    "de Boer", "Mulder", "de Groot", "Bos", "Vos", "Peters", "Hendriks", "van Leeuwen",
    "Dekker", "Brouwer", "de Wit", "Dijkstra", "Vermeer",
    // German names
    "Mueller", "Schmidt", "Schneider", "Fischer", "Weber", "Meyer", "Wagner", "Becker",
    "Schulz", "Hoffmann", "Koch", "Richter", "Wolf", "Schroeder", "Neumann", "Schwarz",
    // French names
    "Martin", "Bernard", "Dubois", "Thomas", "Robert", "Richard", "Petit", "Durand",
    "Leroy", "Moreau", "Simon", "Laurent", "Lefebvre", "Michel", "Garcia", "David",
]

let companies = [
    "Acme Corp", "TechVision", "Global Solutions", "DataStream", "CloudNine Systems",
    "Apex Industries", "Quantum Labs", "NexGen Software", "PrimeWave", "CyberTech",
    "BluePeak Analytics", "Horizon Digital", "Stellar Innovations", "OmniCore",
    "FusionWorks", "Vertex Solutions", "EcoSmart Technologies", "Pinnacle Systems",
    "RedRock Consulting", "SilverLine Media", "GreenLeaf Energy", "IronBridge Capital",
    "SwiftCurrent", "DeepBlue Research", "SkyHigh Networks", "BrightPath Solutions",
    "ClearView Analytics", "FastTrack Digital", "MetaFlow Systems", "NorthStar Group",
    // Dutch companies
    "Philips", "ASML", "Shell Nederland", "ING Group", "Rabobank",
    "KPN", "Randstad", "Wolters Kluwer", "Ahold Delhaize", "Heineken",
    // German companies
    "Siemens", "SAP", "Bosch", "Allianz", "Deutsche Telekom",
    "BASF", "Bayer", "BMW", "Continental", "Infineon",
    // French companies
    "Total Energies", "Sanofi", "BNP Paribas", "AXA", "Capgemini",
    "Dassault Systemes", "Schneider Electric", "Saint-Gobain", "Michelin", "Renault",
]

let companyDomains: [String: String] = {
    var mapping: [String: String] = [:]
    for company in companies {
        let domain = company.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
            .filter { $0.isLetter || $0.isNumber }
        mapping[company] = domain + ".com"
    }
    // Override with realistic domains
    mapping["Shell Nederland"] = "shell.com"
    mapping["ING Group"] = "ing.com"
    mapping["KPN"] = "kpn.com"
    mapping["Deutsche Telekom"] = "telekom.de"
    mapping["BMW"] = "bmw.de"
    mapping["BNP Paribas"] = "bnpparibas.com"
    mapping["Total Energies"] = "totalenergies.com"
    mapping["Schneider Electric"] = "se.com"
    return mapping
}()

let freeProviders = ["gmail.com", "yahoo.com", "hotmail.com", "outlook.com", "icloud.com",
                     "protonmail.com", "live.com", "gmx.com", "web.de", "ziggo.nl"]

let subjects = [
    "Meeting follow-up", "Q%d budget review", "Project update - %@",
    "Re: Proposal for %@", "Invoice #%d attached", "Introduction - %@ team",
    "Quarterly report", "Action items from today's call", "New partnership opportunity",
    "Fw: Conference registration", "Re: Schedule change", "Contract renewal",
    "Team lunch next week", "Important: deadline reminder", "Welcome aboard!",
    "Re: Your inquiry", "Product demo request", "Feedback on presentation",
    "Holiday schedule", "Re: Budget approval needed", "Weekly sync notes",
    "New office location", "Training session reminder", "Client meeting prep",
    "Re: Open position", "Vendor evaluation", "System maintenance notice",
    "Re: Project timeline", "Board meeting agenda", "Customer feedback summary",
]

let titles = [
    "CEO", "CTO", "CFO", "VP of Engineering", "Director of Sales",
    "Senior Developer", "Product Manager", "Marketing Director", "HR Manager",
    "Account Executive", "Solutions Architect", "Data Analyst", "Designer",
    "Operations Manager", "Business Development", "Project Lead", "Consultant",
    "Technical Lead", "Engineering Manager", "Head of Product",
]

let signatureTemplates = [
    """
    --
    %FIRST% %LAST%
    %TITLE%
    %COMPANY%
    """,
    """
    Best regards,
    %FIRST% %LAST%
    %TITLE% | %COMPANY%
    Phone: +31 6 %PHONE%
    """,
    """
    Kind regards,

    %FIRST% %LAST%
    %TITLE%
    %COMPANY%
    www.%DOMAIN%
    """,
    """
    Met vriendelijke groet,

    %FIRST% %LAST%
    %TITLE%
    %COMPANY% | %DOMAIN%
    """,
    """
    Mit freundlichen Gruessen,
    %FIRST% %LAST%
    %TITLE%
    %COMPANY%
    Tel: +49 %PHONE%
    """,
    """
    Cordialement,
    %FIRST% %LAST%
    %TITLE% - %COMPANY%
    """,
]

// MARK: - Helpers

func randomElement<T>(_ array: [T]) -> T {
    array[Int.random(in: 0..<array.count)]
}

func randomPhone() -> String {
    String(format: "%08d", Int.random(in: 10000000...99999999))
}

func randomDate() -> String {
    let year = Int.random(in: 2020...2025)
    let month = Int.random(in: 1...12)
    let day = Int.random(in: 1...28)
    let hour = Int.random(in: 6...22)
    let min = Int.random(in: 0...59)
    let sec = Int.random(in: 0...59)
    let zones = ["+0100", "+0200", "-0500", "-0800", "+0000", "+0530"]
    return String(format: "%02d %@ %d %02d:%02d:%02d %@",
                  day,
                  ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][month - 1],
                  year, hour, min, sec,
                  randomElement(zones))
}

func randomMessageID() -> String {
    let chars = "abcdefghijklmnopqrstuvwxyz0123456789"
    let id = (0..<16).map { _ in randomElement(Array(chars)) }
    return "<\(String(id))@mail.\(randomElement(freeProviders))>"
}

struct Person {
    let firstName: String
    let lastName: String
    let email: String
    let company: String
    let domain: String
    let title: String

    var fullName: String { "\(firstName) \(lastName)" }
}

func generatePerson(useFreeProvider: Bool = false) -> Person {
    let first = randomElement(firstNames)
    let last = randomElement(lastNames)
    let company = randomElement(companies)
    let domain: String
    let email: String

    if useFreeProvider {
        let provider = randomElement(freeProviders)
        let formats = [
            "\(first.lowercased()).\(last.lowercased().replacingOccurrences(of: " ", with: ""))@\(provider)",
            "\(first.lowercased())\(last.lowercased().replacingOccurrences(of: " ", with: "").prefix(1))@\(provider)",
            "\(first.lowercased().prefix(1))\(last.lowercased().replacingOccurrences(of: " ", with: ""))@\(provider)",
            "\(first.lowercased())_\(last.lowercased().replacingOccurrences(of: " ", with: "_"))@\(provider)",
        ]
        email = randomElement(formats)
        domain = provider
    } else {
        let compDomain = companyDomains[company] ?? "company.com"
        let formats = [
            "\(first.lowercased()).\(last.lowercased().replacingOccurrences(of: " ", with: "."))@\(compDomain)",
            "\(first.lowercased().prefix(1)).\(last.lowercased().replacingOccurrences(of: " ", with: "."))@\(compDomain)",
            "\(first.lowercased())\(last.lowercased().replacingOccurrences(of: " ", with: "").prefix(1))@\(compDomain)",
            "\(first.lowercased())@\(compDomain)",
        ]
        email = randomElement(formats)
        domain = compDomain
    }

    return Person(
        firstName: first,
        lastName: last,
        email: email,
        company: company,
        domain: domain,
        title: randomElement(titles)
    )
}

func generateSubject() -> String {
    var subj = randomElement(subjects)
    subj = subj.replacingOccurrences(of: "%d", with: "\(Int.random(in: 1000...9999))")
    subj = subj.replacingOccurrences(of: "%@", with: randomElement(companies))
    return subj
}

func generateSignature(_ person: Person) -> String {
    var sig = randomElement(signatureTemplates)
    sig = sig.replacingOccurrences(of: "%FIRST%", with: person.firstName)
    sig = sig.replacingOccurrences(of: "%LAST%", with: person.lastName)
    sig = sig.replacingOccurrences(of: "%TITLE%", with: person.title)
    sig = sig.replacingOccurrences(of: "%COMPANY%", with: person.company)
    sig = sig.replacingOccurrences(of: "%DOMAIN%", with: person.domain)
    sig = sig.replacingOccurrences(of: "%PHONE%", with: randomPhone())
    return sig
}

func generateBody(from: Person, to: Person) -> String {
    let greetings = ["Hi \(to.firstName),", "Dear \(to.firstName),", "Hello \(to.firstName),",
                     "Hey \(to.firstName),", "\(to.firstName),"]
    let bodies = [
        "I wanted to follow up on our conversation from last week. Please find the updated proposal attached.",
        "Thank you for your email. I've reviewed the documents and have a few questions about the timeline.",
        "Just a quick note to confirm our meeting for tomorrow at 10:00 AM. Looking forward to it.",
        "I hope this email finds you well. I'm reaching out regarding the \(from.company) partnership.",
        "Please see below for the action items we discussed. Let me know if you have any questions.",
        "Attached is the quarterly report for your review. The highlights are on page 3.",
        "I'd like to schedule a call to discuss the project roadmap. What times work for you this week?",
        "Thanks for the introduction! I'd love to learn more about what \(to.company) is working on.",
        "Following up on the invoice from last month. Could you confirm receipt?",
        "Great meeting you at the conference. Let's definitely stay in touch.",
    ]

    var body = randomElement(greetings) + "\n\n"
    body += randomElement(bodies) + "\n\n"

    // Sometimes add a quoted/forwarded section
    if Int.random(in: 0..<5) == 0 {
        let quotedPerson = generatePerson(useFreeProvider: Bool.random())
        body += "\n--- Forwarded message ---\n"
        body += "From: \(quotedPerson.fullName) <\(quotedPerson.email)>\n"
        body += "Date: \(randomDate())\n"
        body += "Subject: \(generateSubject())\n\n"
        body += randomElement(bodies) + "\n"
    }

    // Add signature
    body += "\n" + generateSignature(from) + "\n"

    return body
}

func generateEML(index: Int) -> (filename: String, content: String) {
    let from = generatePerson(useFreeProvider: Int.random(in: 0..<3) == 0)  // 33% free providers
    let to = generatePerson(useFreeProvider: Int.random(in: 0..<3) == 0)
    let subject = generateSubject()
    let date = randomDate()
    let messageID = randomMessageID()

    var headers = """
    From: \(from.fullName) <\(from.email)>
    To: \(to.fullName) <\(to.email)>
    Subject: \(subject)
    Date: \(date)
    Message-ID: \(messageID)
    MIME-Version: 1.0
    Content-Type: text/plain; charset="utf-8"
    Content-Transfer-Encoding: 7bit
    """

    // Sometimes add CC
    if Int.random(in: 0..<4) == 0 {
        let cc = generatePerson(useFreeProvider: Bool.random())
        headers += "\nCC: \(cc.fullName) <\(cc.email)>"
    }

    let body = generateBody(from: from, to: to)
    let filename = String(format: "email_%05d.eml", index)

    return (filename, headers + "\n\n" + body)
}

// MARK: - Generation

print("Generating 10,000 test emails in \(outputDir.path)...")

let total = 10_000
for i in 1...total {
    let (filename, content) = generateEML(index: i)
    let fileURL = outputDir.appendingPathComponent(filename)
    try content.write(to: fileURL, atomically: true, encoding: .utf8)

    if i % 1000 == 0 {
        print("  \(i)/\(total) files generated...")
    }
}

print("Done! Generated \(total) .eml files in \(outputDir.path)")
