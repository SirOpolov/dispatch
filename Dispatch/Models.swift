import Foundation
import GlassMail
import GlassUI
import Security

struct Account: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = ""
    var email = ""
    var user = ""
    var imapHost = ""
    var imapPort = 993
    var smtpHost = ""
    var smtpPort = 465
    var spam: String?
    var trash: String?
    var sent: String?
    var folders: [String]?
    var retention: [String: Int]?

    var title: String {
        name.isEmpty ? email : name
    }

    func folder(_ filter: Filter) -> String? {
        switch filter {
        case .unread, .read, .all: "INBOX"
        case .folder(let name): name
        default: nil
        }
    }

    var login: String {
        user.isEmpty ? email : user
    }

    var otherFolders: [String] {
        (folders ?? []).filter { $0.uppercased() != "INBOX" && $0 != spam && $0 != trash }
    }

    var syncedFolders: [String] {
        ["INBOX"] + otherFolders + [spam, trash].compactMap { $0 }
    }

    func title(_ filter: Filter) -> String {
        switch filter {
        case .unread: tr("Unread")
        case .read: tr("Read")
        case .all: tr("All")
        case .favorites: tr("Favorites")
        case .verified: tr("Verified")
        case .shared: tr("All Emails")
        case .folder(let name):
            name == spam ? tr("Spam") : name == trash ? tr("Trash") : name == sent ? tr("Sent") : folderName(name)
        }
    }

    func icon(_ filter: Filter) -> String {
        switch filter {
        case .unread: return "envelope.badge"
        case .read: return "envelope.open"
        case .all: return "tray.full"
        case .favorites: return "star"
        case .verified: return "checkmark.seal"
        case .shared: return "tray.2"
        case .folder(let name):
            let lower = folderName(name).lowercased()
            if name == spam { return "xmark.bin" }
            if name == trash { return "trash" }
            if name == sent { return "paperplane" }
            if lower.contains("entw") || lower.contains("draft") { return "doc" }
            if lower.contains("archiv") { return "archivebox" }
            return "folder"
        }
    }
}

struct Provider: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = ""
    var imapHost = ""
    var imapPort = 993
    var smtpHost = ""
    var smtpPort = 465

    func fits(_ account: Account) -> Bool {
        account.imapHost == imapHost && account.imapPort == imapPort && account.smtpHost == smtpHost && account.smtpPort == smtpPort
    }
}

let defaultProviders = [
    Provider(name: "Strato", imapHost: "imap.strato.de", imapPort: 993, smtpHost: "smtp.strato.de", smtpPort: 465),
    Provider(name: "WEB.DE", imapHost: "imap.web.de", imapPort: 993, smtpHost: "smtp.web.de", smtpPort: 587),
]

struct Mail: Codable, Identifiable, Hashable {
    let uid: Int
    let folder: String
    var from: String
    var to: String
    var cc: String
    var subject: String
    var date: Date
    var seen: Bool
    var flagged: Bool
    var messageID: String
    var account: UUID?
    var fetched: Date?

    var id: String {
        (account?.uuidString ?? "") + "/" + folder + "/" + String(uid)
    }

    var inbox: Bool {
        folder.uppercased() == "INBOX"
    }
}

enum Filter: Hashable {
    case unread, read, all, favorites, verified, shared
    case folder(String)
}

enum Destination: Equatable {
    case inbox, spam, trash
    case folder(String)
}

func expired(_ mails: [Mail], days: Int, now: Date) -> [Mail] {
    let limit = now.addingTimeInterval(-Double(days) * 86400)
    return mails.filter { !$0.flagged && ($0.fetched ?? now) <= limit }
}

func matches(_ rule: String, _ from: String) -> Bool {
    let sender = address(from).lowercased()
    var pattern = rule.trimmingCharacters(in: .whitespaces).lowercased()
    if pattern.hasPrefix("*") {
        pattern.removeFirst()
    }
    if pattern.isEmpty {
        return false
    }
    if pattern.hasPrefix("@") {
        return sender.hasSuffix(pattern)
    }
    if !pattern.contains("@") {
        return sender.hasSuffix("@" + pattern)
    }
    return sender == pattern
}

struct Draft: Identifiable {
    let id = UUID()
    var account: UUID?
    var to = ""
    var cc = ""
    var subject = ""
    var body = ""
    var attachments: [MailAttachment] = []
    var reply = ""
}

/// The mail `account` sends for `draft`: sender name and address, the typed recipients, subject, text, attachments
/// and the message id it answers.
func outgoing(account: Account, draft: Draft) -> OutgoingMail {
    OutgoingMail(from: account.email, name: account.name, to: addresses(draft.to), cc: addresses(draft.cc), subject: draft.subject, body: draft.body, attachments: draft.attachments, inReplyTo: draft.reply)
}

func folderName(_ name: String) -> String {
    let last = name.split(whereSeparator: { $0 == "/" || $0 == "." }).last.map(String.init) ?? name
    var result = ""
    var rest = Substring(last)
    while let amp = rest.firstIndex(of: "&") {
        result += rest[..<amp]
        let after = rest[rest.index(after: amp)...]
        guard let dash = after.firstIndex(of: "-") else {
            return result + after
        }
        let chunk = after[..<dash]
        if chunk.isEmpty {
            result += "&"
        } else {
            var encoded = chunk.replacingOccurrences(of: ",", with: "/")
            while encoded.count % 4 != 0 {
                encoded += "="
            }
            if let data = Data(base64Encoded: encoded), let text = String(data: data, encoding: .utf16BigEndian) {
                result += text
            }
        }
        rest = after[after.index(after: dash)...]
    }
    return result + rest
}

func savePassword(_ password: String, for id: UUID) {
    deletePassword(for: id)
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "dispatch",
        kSecAttrAccount as String: id.uuidString,
        kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        kSecValueData as String: Data(password.utf8),
    ]
    SecItemAdd(query as CFDictionary, nil)
}

func loadPassword(for id: UUID) -> String {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "dispatch",
        kSecAttrAccount as String: id.uuidString,
        kSecReturnData as String: true,
        kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var result: AnyObject?
    SecItemCopyMatching(query as CFDictionary, &result)
    return (result as? Data).map { String(decoding: $0, as: UTF8.self) } ?? ""
}

func deletePassword(for id: UUID) {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "dispatch",
        kSecAttrAccount as String: id.uuidString,
    ]
    SecItemDelete(query as CFDictionary)
}
