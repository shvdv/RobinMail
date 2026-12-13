import Foundation

enum RegexPatterns {
    static let emailPattern = #"[a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}"#

    static let phonePattern = #"[\+]?[(]?[0-9]{1,4}[)]?[-\s./0-9]{7,15}"#

    static let titleKeywords: Set<String> = [
        "ceo", "cto", "cfo", "coo", "cio", "vp", "svp", "evp",
        "president", "director", "manager", "engineer", "developer",
        "analyst", "consultant", "partner", "associate", "coordinator",
        "specialist", "architect", "designer", "lead", "head",
        "officer", "founder", "owner", "chairman", "advisor",
    ]

    static let nameTitles: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "sir", "madam",
        "mr.", "mrs.", "ms.", "dr.", "prof.",
    ]

    static let nameSuffixes: Set<String> = [
        "jr", "jr.", "sr", "sr.", "ii", "iii", "iv",
        "phd", "ph.d.", "md", "m.d.", "esq", "esq.",
    ]

    static let freeEmailProviders: Set<String> = [
        "gmail.com", "yahoo.com", "hotmail.com", "outlook.com",
        "aol.com", "icloud.com", "mail.com", "protonmail.com",
        "live.com", "msn.com", "ymail.com", "me.com",
        "zoho.com", "fastmail.com", "tutanota.com",
        "gmx.com", "gmx.net", "web.de", "t-online.de",
        "orange.fr", "free.fr", "laposte.net",
        "xs4all.nl", "ziggo.nl", "kpnmail.nl", "hetnet.nl",
    ]

    /// Matches LinkedIn profile URLs (personal or company).
    /// Captures: https://linkedin.com/in/username or https://www.linkedin.com/company/name
    static let linkedInURLPattern = #"https?://(?:www\.)?linkedin\.com/(?:in|pub|company)/[\w\-\.]+"#

    static let signatureDelimiters = [
        "-- ", "--", "___", "---",
        "best regards", "kind regards", "regards",
        "met vriendelijke groet", "mvg",
        "sincerely", "cheers", "thanks",
        "sent from my iphone", "sent from my ipad",
        "get outlook for",
    ]
}
